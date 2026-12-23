using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.ComponentModel.Composition;
using System.Diagnostics;
using System.IO;
using System.Text;
using Microsoft.Xrm.Tooling.PackageDeployment.CrmPackageExtentionBase;

namespace ALM4Dataverse.PackageDeployer
{
    [Export(typeof(IImportExtensions))]
    public class PackageImportExtension : ImportExtension
    {
        private readonly Dictionary<string, string> _runtimeSettings = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        private bool _deploymentCompleted;

        public override string GetImportPackageDataFolderName => "PkgAssets";

        public override string GetNameOfImport(bool plural) =>
            plural ? "ALM4Dataverse Deployment Packages" : "ALM4Dataverse Deployment Package";

        public override string GetImportPackageDescriptionText =>
            "Deploys Dataverse solutions using ALM4Dataverse PowerShell scripts.";

        public override string GetLongNameOfImport =>
            "ALM4Dataverse Deployment Package";

        public override void InitializeCustomExtension()
        {
            PackageLog.Log("ALM4Dataverse Package Deployer initializing...");

            if (RuntimeSettings != null)
            {
                foreach (var setting in RuntimeSettings)
                {
                    var value = setting.Value?.ToString() ?? "";
                    _runtimeSettings[setting.Key] = value;
                    PackageLog.Log($"Runtime Setting received: {setting.Key}");
                }
            }
        }

        public override UserRequestedImportAction OverrideSolutionImportDecision(
            string solutionUniqueName,
            Version organizationVersion,
            Version packageSolutionVersion,
            Version deployedSolutionVersion,
            Version inboundSolutionVersion,
            ImportAction systemSelectedImportAction)
        {
            if (systemSelectedImportAction != ImportAction.Import)
            {
                return UserRequestedImportAction.Default;
            }

            PackageLog.Log($"Skipping native import of '{solutionUniqueName}'; ALM4Dataverse scripts import solutions in configured order.");
            return UserRequestedImportAction.Skip;
        }

        public override bool BeforeImportStage()
        {
            if (_deploymentCompleted)
            {
                return true;
            }

            PackageLog.Log("Running ALM4Dataverse deployment through PowerShell scripts...");
            _deploymentCompleted = RunDeploymentScript();
            return _deploymentCompleted;
        }

        public override bool AfterPrimaryImport()
        {
            // The complete deployment runs once in BeforeImportStage while the package
            // is intact. Native solution imports are skipped above, so there is no
            // second phase of package work to perform.
            return true;
        }

        private bool RunDeploymentScript()
        {
            string pkgDir = null;
            Exception deploymentFailure = null;
            try
            {
                pkgDir = GetPkgAssetsPath();
                var envUrl = GetEnvironmentUrl();

                PackageLog.Log($"Package assets directory: {pkgDir}");
                PackageLog.Log($"Environment URL: {envUrl}");

                var scriptsDir = Path.Combine(pkgDir, "alm", "pipelines", "scripts");
                var scriptLines = new List<string>
                {
                    "$ErrorActionPreference = 'Stop'",
                    // PAC is already installed and running this package. Restoring the
                    // bundled modules and locked dependencies must not reinstall PAC
                    // while pac package deploy is active.
                    $"& '{Escape(Path.Combine(scriptsDir, "installdependencies.ps1"))}' -ForPlaywrightTests -SkipPacInstall",
                    // Use Package Deployer's access token when available; otherwise sign in
                    // through the same non-interactive Azure identity path as the pipeline.
                    "if ($env:DATAVERSE_ACCESS_TOKEN) {",
                    $"  Get-DataverseConnection -SetAsDefault -Url '{Escape(envUrl)}' -AccessToken {{ $env:DATAVERSE_ACCESS_TOKEN }}",
                    "} else {",
                    $"  & '{Escape(Path.Combine(scriptsDir, "connect.ps1"))}' -Url '{Escape(envUrl)}'",
                    "}"
                };

                var deployArguments = $"-ArtifactsPath '{Escape(pkgDir)}'";
                if (_runtimeSettings.TryGetValue("ALM4DATAVERSE_PACKAGE_OPERATION", out var operation) &&
                    (operation == "DEPLOY" || operation == "BUILD_VALIDATION"))
                {
                    deployArguments += $" -Operation '{Escape(operation)}'";
                }
                scriptLines.Add($"& '{Escape(Path.Combine(scriptsDir, "deploy.ps1"))}' {deployArguments}");

                var script = string.Join(Environment.NewLine, scriptLines);
                var environmentVariables = BuildEnvironmentVariables(envUrl);
                RunPowerShell(script, pkgDir, environmentVariables);
            }
            catch (Exception ex)
            {
                deploymentFailure = ex;
            }

            // Preserve receipts and UI test reports even when the packaged deployment or
            // Playwright run failed, without hiding the original deployment failure.
            Exception outputCopyFailure = null;
            if (!string.IsNullOrEmpty(pkgDir) && Directory.Exists(pkgDir))
            {
                try
                {
                    CopyDeploymentOutputs(pkgDir);
                }
                catch (Exception ex)
                {
                    outputCopyFailure = ex;
                }
            }

            if (deploymentFailure != null)
            {
                if (outputCopyFailure != null)
                {
                    PackageLog.Log($"Could not copy deployment outputs after failure: {outputCopyFailure}");
                }
                PackageLog.Log($"ALM4Dataverse deployment failed: {deploymentFailure}");
                RaiseFailEvent(deploymentFailure.Message, deploymentFailure);
                return false;
            }
            if (outputCopyFailure != null)
            {
                PackageLog.Log($"Could not copy deployment outputs: {outputCopyFailure}");
                RaiseFailEvent(outputCopyFailure.Message, outputCopyFailure);
                return false;
            }

            PackageLog.Log("ALM4Dataverse deployment completed successfully.");
            return true;
        }

        /// <summary>
        /// Builds the environment variables for the spawned PowerShell process.
        /// Runtime settings are mapped to environment variables so deployment scripts
        /// read the same connection references, environment variables and service
        /// account values supplied by the pipeline. Package settings also carry the
        /// outer operation when BUILD validation or DEPLOY initiated the deployment.
        /// </summary>
        private Dictionary<string, string> BuildEnvironmentVariables(string environmentUrl)
        {
            var env = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            env["DATAVERSE_URL"] = environmentUrl;

            foreach (var setting in _runtimeSettings)
            {
                env[setting.Key] = setting.Value;
                PackageLog.Log($"Setting env var from runtime setting: {setting.Key}");
            }

            env["ALM4DATAVERSE_IN_PACKAGE_DEPLOY"] = "true";

            var outerArtifactsPath = Environment.GetEnvironmentVariable("ALM4DATAVERSE_OUTER_ARTIFACTS_PATH");
            if (!string.IsNullOrWhiteSpace(outerArtifactsPath))
            {
                env["ALM4DATAVERSE_OUTER_ARTIFACTS_PATH"] = outerArtifactsPath;
            }

            try
            {
                var token = CrmSvc?.CurrentAccessToken;
                if (!string.IsNullOrEmpty(token) && !env.ContainsKey("DATAVERSE_ACCESS_TOKEN"))
                {
                    env["DATAVERSE_ACCESS_TOKEN"] = token;
                }
            }
            catch (Exception ex)
            {
                PackageLog.Log($"Package Deployer access token is unavailable; deployment will use the configured Azure credential. {ex.Message}");
            }

            return env;
        }

        private string GetPkgAssetsPath()
        {
            var assemblyDir = Path.GetDirectoryName(GetType().Assembly.Location);
            var pkgDir = Path.Combine(assemblyDir!, GetImportPackageDataFolderName);

            if (!Directory.Exists(pkgDir))
                throw new DirectoryNotFoundException(
                    $"Package assets directory not found: {pkgDir}");

            return pkgDir;
        }

        private string GetEnvironmentUrl()
        {
            var orgUri = CrmSvc?.CrmConnectOrgUriActual;
            if (orgUri == null)
                throw new InvalidOperationException(
                    "Not connected to a Dataverse environment. Ensure Package Deployer has an active connection.");

            return $"{orgUri.Scheme}://{orgUri.Host}";
        }

        private void RunPowerShell(string script, string workingDirectory, Dictionary<string, string> additionalEnvVars)
        {
            RestorePowerShellModuleAssemblies(workingDirectory);

            var encodedScript = Convert.ToBase64String(Encoding.Unicode.GetBytes(script));
            var startInfo = new ProcessStartInfo
            {
                FileName = "pwsh.exe",
                Arguments = "-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -EncodedCommand " + encodedScript,
                WorkingDirectory = workingDirectory,
                UseShellExecute = false,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                CreateNoWindow = true
            };
            foreach (var kvp in additionalEnvVars)
                startInfo.EnvironmentVariables[kvp.Key] = kvp.Value;

            using (var process = new Process { StartInfo = startInfo })
            {
                try
                {
                    if (!process.Start())
                        throw new InvalidOperationException("PowerShell 7 process failed to start.");
                }
                catch (Win32Exception ex)
                {
                    throw new InvalidOperationException(
                        "PowerShell 7 (pwsh.exe) must be installed and available on PATH to run this package.", ex);
                }

                var standardOutputTask = process.StandardOutput.ReadToEndAsync();
                var standardErrorTask = process.StandardError.ReadToEndAsync();
                process.WaitForExit();

                var standardOutput = standardOutputTask.GetAwaiter().GetResult();
                var standardError = standardErrorTask.GetAwaiter().GetResult();
                foreach (var line in standardOutput.Split(new[] { "\r\n", "\n" }, StringSplitOptions.RemoveEmptyEntries))
                    PackageLog.Log(line);
                foreach (var line in standardError.Split(new[] { "\r\n", "\n" }, StringSplitOptions.RemoveEmptyEntries))
                    PackageLog.Log($"PowerShell stderr: {line}");

                if (process.ExitCode != 0)
                {
                    var message = new StringBuilder($"PowerShell deployment process failed with exit code {process.ExitCode}.");
                    var details = !string.IsNullOrWhiteSpace(standardError) ? standardError : standardOutput;
                    if (!string.IsNullOrWhiteSpace(details))
                        message.AppendLine().Append(details.Trim());
                    throw new InvalidOperationException(message.ToString());
                }
            }
        }

        private void RestorePowerShellModuleAssemblies(string packageAssetsDirectory)
        {
            var modulesDirectory = Path.Combine(packageAssetsDirectory, "modules");
            if (!Directory.Exists(modulesDirectory))
                return;

            var preservedAssemblies = Directory.GetFiles(
                modulesDirectory,
                "*.dll.bin",
                SearchOption.AllDirectories
            );
            foreach (var preservedAssembly in preservedAssemblies)
            {
                var assemblyPath = preservedAssembly.Substring(
                    0,
                    preservedAssembly.Length - ".bin".Length
                );
                if (File.Exists(assemblyPath))
                    throw new IOException($"Cannot restore packaged module assembly because '{assemblyPath}' already exists.");

                File.Move(preservedAssembly, assemblyPath);
            }

            if (preservedAssemblies.Length > 0)
                PackageLog.Log($"Restored {preservedAssemblies.Length} packaged PowerShell module assemblies.");
        }

        private void CopyDeploymentOutputs(string packageAssetsDirectory)
        {
            var outerArtifactsPath = Environment.GetEnvironmentVariable("ALM4DATAVERSE_OUTER_ARTIFACTS_PATH");
            if (string.IsNullOrWhiteSpace(outerArtifactsPath))
            {
                return;
            }

            var destinationRoot = Path.GetFullPath(outerArtifactsPath);
            foreach (var directoryName in new[] { "deployment-receipts", "playwright-report", "playwright-results" })
            {
                var sourceDirectory = Path.Combine(packageAssetsDirectory, directoryName);
                if (!Directory.Exists(sourceDirectory))
                {
                    continue;
                }

                foreach (var sourceFile in Directory.GetFiles(sourceDirectory, "*", SearchOption.AllDirectories))
                {
                    var relativePath = sourceFile.Substring(sourceDirectory.Length).TrimStart(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
                    var destinationFile = Path.GetFullPath(Path.Combine(destinationRoot, directoryName, relativePath));
                    if (!destinationFile.StartsWith(destinationRoot, StringComparison.OrdinalIgnoreCase))
                    {
                        throw new InvalidOperationException($"Deployment output path '{relativePath}' resolves outside the artifact directory.");
                    }
                    Directory.CreateDirectory(Path.GetDirectoryName(destinationFile)!);
                    File.Copy(sourceFile, destinationFile, true);
                    PackageLog.Log($"Copied deployment output: {directoryName}/{relativePath}");
                }
            }
        }

        private static string Escape(string value) => value.Replace("'", "''");
    }
}
