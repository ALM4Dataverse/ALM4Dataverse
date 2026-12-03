using System.Diagnostics;
using System.Reflection;
using System.Text.Json;

const string toolName = "alm4dataverse";

try
{
    var requiredVersion = FindManifestVersion(Environment.CurrentDirectory);
    var toolVersion = GetToolVersion();
    if (requiredVersion is not null && !string.Equals(requiredVersion, toolVersion, StringComparison.OrdinalIgnoreCase))
    {
        throw new InvalidOperationException(
            $"The ALM4Dataverse tool version does not match this repository. " +
            $"This repository requires {requiredVersion}, but the running tool is {toolVersion}. " +
            $"From the repository root, run 'dotnet tool restore' to use the manifest version, " +
            $"or install the required global version with 'dotnet tool install --global {toolName} --version {requiredVersion}'.");
    }

    if (args.Length == 0 || args[0] is "--help" or "-h")
    {
        PrintUsage();
        return args.Length == 0 ? 1 : 0;
    }

    var provider = args[0].ToLowerInvariant();
    var scriptName = provider switch
    {
        "github" => "setup-github.ps1",
        "azdo" or "azure-devops" => "setup-azdo.ps1",
        _ => throw new ArgumentException($"Unknown provider '{args[0]}'. Use 'github' or 'azdo'.")
    };

    var scriptPath = Path.Combine(AppContext.BaseDirectory, scriptName);
    if (!File.Exists(scriptPath))
    {
        throw new FileNotFoundException(
            $"The {toolName} package is missing its {scriptName} setup script. Reinstall the tool or use the script fallback from the release assets.",
            scriptPath);
    }

    var powerShell = OperatingSystem.IsWindows() ? "pwsh.exe" : "pwsh";
    var startInfo = new ProcessStartInfo(powerShell)
    {
        UseShellExecute = false,
        WorkingDirectory = Environment.CurrentDirectory
    };
    startInfo.ArgumentList.Add("-NoLogo");
    startInfo.ArgumentList.Add("-NoProfile");
    startInfo.ArgumentList.Add("-File");
    startInfo.ArgumentList.Add(scriptPath);
    foreach (var argument in args.Skip(1))
    {
        startInfo.ArgumentList.Add(argument);
    }

    using var process = Process.Start(startInfo)
        ?? throw new InvalidOperationException($"Could not start '{powerShell}'. Install PowerShell 7 and try again.");
    await process.WaitForExitAsync();
    return process.ExitCode;
}
catch (Exception exception)
{
    Console.Error.WriteLine($"ERROR: {exception.Message}");
    return 1;
}

static string GetToolVersion()
{
    var version = Assembly.GetEntryAssembly()?.GetName().Version?.ToString(3);
    return string.IsNullOrWhiteSpace(version) ? throw new InvalidOperationException("The tool version is unavailable.") : version;
}

static string? FindManifestVersion(string startDirectory)
{
    var directory = new DirectoryInfo(startDirectory);
    while (directory is not null)
    {
        var manifestPath = Path.Combine(directory.FullName, ".config", "dotnet-tools.json");
        if (File.Exists(manifestPath))
        {
            using var document = JsonDocument.Parse(File.ReadAllText(manifestPath));
            if (document.RootElement.TryGetProperty("tools", out var tools) &&
                tools.TryGetProperty(toolName, out var tool) &&
                tool.TryGetProperty("version", out var version))
            {
                return version.GetString();
            }

            return null;
        }

        directory = directory.Parent;
    }

    return null;
}

static void PrintUsage()
{
    Console.WriteLine("ALM4Dataverse guided setup");
    Console.WriteLine();
    Console.WriteLine("Usage: alm4dataverse <github|azdo> [setup options]");
    Console.WriteLine();
    Console.WriteLine("The repository's .config/dotnet-tools.json is checked before setup runs.");
}
