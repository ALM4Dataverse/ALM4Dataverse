# Shared library: dot-sourced after the common setup sources. The console flow stays
# in charge of setup decisions; web mode swaps the presentation and input helpers at
# runtime, so both front ends execute the same provisioning code.
function Get-SetupWebServerType {
    <#
    .SYNOPSIS
        Compiles and returns the loopback HTTP host used by browser setup.
    .DESCRIPTION
        The server type is process-wide and compiled once. It serves only loopback
        requests and never calls back into a PowerShell runspace, so browser polling
        continues while setup waits inside a blocking prompt.
    .OUTPUTS
        System.Type for ALM4Dataverse.SetupWebHost.
    #>
    [CmdletBinding()]
    [OutputType([type])]
    param()

    $typeName = 'ALM4Dataverse.SetupWebHost'
    $existingType = ([System.Management.Automation.PSTypeName]$typeName).Type
    if ($null -ne $existingType) {
        return $existingType
    }

    $source = @'
using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.IO;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Threading;

namespace ALM4Dataverse
{
    // Local-only HTTP host for the browser setup experience. It owns no PowerShell
    // state so request threads never need a runspace; the setup thread exchanges a
    // JSON state snapshot and JSON actions through this object.
    public sealed class SetupWebHost : IDisposable
    {
        private sealed class WebAsset
        {
            public string ContentType;
            public byte[] Body;
        }

        private readonly object syncRoot = new object();
        private readonly Dictionary<string, WebAsset> assets =
            new Dictionary<string, WebAsset>(StringComparer.OrdinalIgnoreCase);
        private readonly ConcurrentQueue<string> actionQueue = new ConcurrentQueue<string>();
        private readonly AutoResetEvent actionSignal = new AutoResetEvent(false);
        private TcpListener listener;
        private Thread acceptThread;
        private volatile bool running;
        private int port;
        private string token = "";
        private string stateJson = "{}";
        private long stateVersion;
        private string deviceCode = "";
        private string copilotRepositoryRoot = "";
        private string copilotRepositoryBridgeToken = "";
        private DateTime lastRequestUtc = DateTime.MinValue;
        private bool rootTokenRedirect;
        private string heartbeatPath = "";
        private DateTime lastHeartbeatWriteUtc = DateTime.MinValue;

        public int Port
        {
            get { return port; }
        }

        public bool IsRunning
        {
            get { return running; }
        }

        public DateTime LastRequestUtc
        {
            get
            {
                lock (syncRoot)
                {
                    return lastRequestUtc;
                }
            }
        }

        public void Start(int preferredPort)
        {
            Start(preferredPort, false);
        }

        public void Start(int preferredPort, bool allowRemoteConnections)
        {
            if (running)
            {
                return;
            }

            listener = new TcpListener(allowRemoteConnections ? IPAddress.Any : IPAddress.Loopback, preferredPort < 0 ? 0 : preferredPort);
            listener.Start();
            port = ((IPEndPoint)listener.LocalEndpoint).Port;
            running = true;
            acceptThread = new Thread(AcceptLoop);
            acceptThread.IsBackground = true;
            acceptThread.Name = "ALM4DataverseSetupWeb";
            acceptThread.Start();
        }

        public void Stop()
        {
            running = false;
            actionSignal.Set();
            TcpListener currentListener = listener;
            listener = null;
            if (currentListener != null)
            {
                try
                {
                    currentListener.Stop();
                }
                catch (SocketException)
                {
                }
            }
        }

        public void Dispose()
        {
            Stop();
        }

        public void SetToken(string value)
        {
            lock (syncRoot)
            {
                token = value ?? "";
            }
        }

        public void SetRootTokenRedirect(bool enabled)
        {
            lock (syncRoot)
            {
                rootTokenRedirect = enabled;
            }
        }

        public void SetHeartbeatPath(string path)
        {
            lock (syncRoot)
            {
                heartbeatPath = path ?? "";
            }
        }

        public void SetCopilotRepositoryRoot(string value)
        {
            lock (syncRoot)
            {
                copilotRepositoryRoot = value ?? "";
            }
        }

        public void SetCopilotRepositoryBridgeToken(string value)
        {
            lock (syncRoot)
            {
                copilotRepositoryBridgeToken = value ?? "";
            }
        }

        // The browser polls /api/state while setup waits on a prompt. Touch a small
        // sibling file so launchers can distinguish an idle wizard from a dead host.
        private void TouchHeartbeat()
        {
            string path;
            lock (syncRoot)
            {
                path = heartbeatPath;
                if (string.IsNullOrEmpty(path))
                {
                    return;
                }
                if ((DateTime.UtcNow - lastHeartbeatWriteUtc).TotalSeconds < 5)
                {
                    return;
                }
                lastHeartbeatWriteUtc = DateTime.UtcNow;
            }

            try
            {
                string temp = path + ".tmp";
                File.WriteAllText(temp, DateTimeOffset.UtcNow.ToString("o"));
                if (File.Exists(path))
                {
                    File.Replace(temp, path, null);
                }
                else
                {
                    File.Move(temp, path);
                }
            }
            catch
            {
                try
                {
                    if (File.Exists(path + ".tmp"))
                    {
                        File.Delete(path + ".tmp");
                    }
                }
                catch
                {
                }
            }
        }

        public void SetAsset(string path, string contentType, string content)
        {
            WebAsset asset = new WebAsset();
            asset.ContentType = contentType;
            asset.Body = Encoding.UTF8.GetBytes(content ?? "");
            SetAsset(path, asset);
        }

        public void SetBinaryAsset(string path, string contentType, byte[] content)
        {
            WebAsset asset = new WebAsset();
            asset.ContentType = contentType;
            asset.Body = content ?? new byte[0];
            SetAsset(path, asset);
        }

        private void SetAsset(string path, WebAsset asset)
        {
            string key = NormalizePath(path);
            lock (syncRoot)
            {
                assets[key] = asset;
            }
        }

        public void SetState(string json)
        {
            lock (syncRoot)
            {
                stateJson = string.IsNullOrEmpty(json) ? "{}" : json;
                stateVersion++;
            }
        }

        public long GetStateVersion()
        {
            lock (syncRoot)
            {
                return stateVersion;
            }
        }

        public void PublishDeviceCode(string message)
        {
            lock (syncRoot)
            {
                deviceCode = message ?? "";
            }
        }

        public void ClearDeviceCode()
        {
            lock (syncRoot)
            {
                deviceCode = "";
            }
        }

        public string WaitForAction(int timeoutMs)
        {
            DateTime deadline = timeoutMs < 0 ? DateTime.MaxValue : DateTime.UtcNow.AddMilliseconds(timeoutMs);
            while (running)
            {
                string value;
                if (actionQueue.TryDequeue(out value))
                {
                    return value;
                }

                int waitMilliseconds = 50;
                if (timeoutMs >= 0)
                {
                    double remaining = (deadline - DateTime.UtcNow).TotalMilliseconds;
                    if (remaining <= 0)
                    {
                        return null;
                    }
                    if (remaining < waitMilliseconds)
                    {
                        waitMilliseconds = (int)remaining;
                    }
                }
                actionSignal.WaitOne(waitMilliseconds);
            }

            return null;
        }

        private void EnqueueAction(string json)
        {
            actionQueue.Enqueue(string.IsNullOrEmpty(json) ? "{}" : json);
            actionSignal.Set();
        }

        private void AcceptLoop()
        {
            while (running)
            {
                TcpClient client = null;
                try
                {
                    client = listener.AcceptTcpClient();
                }
                catch (Exception)
                {
                    if (!running)
                    {
                        return;
                    }
                    Thread.Sleep(25);
                    continue;
                }

                ThreadPool.QueueUserWorkItem(HandleClient, client);
            }
        }

        private void HandleClient(object stateObject)
        {
            TcpClient client = (TcpClient)stateObject;
            try
            {
                client.ReceiveTimeout = 10000;
                client.SendTimeout = 10000;
                using (NetworkStream stream = client.GetStream())
                {
                    string method;
                    string rawTarget;
                    Dictionary<string, string> headers;
                    if (!ReadRequestHead(stream, out method, out rawTarget, out headers))
                    {
                        return;
                    }

                    byte[] body = ReadRequestBody(stream, headers);
                    if (body == null)
                    {
                        WriteResponse(stream, 413, "Payload Too Large", "text/plain; charset=utf-8", Encoding.UTF8.GetBytes("Request body is too large."));
                        return;
                    }
                    HandleRequest(method, rawTarget, headers, body, stream);
                }
            }
            catch (Exception)
            {
                // A browser can close a request early; a failed request must not stop
                // the local listener or surface as a setup failure.
            }
            finally
            {
                try
                {
                    client.Close();
                }
                catch (Exception)
                {
                }
            }
        }

        private void HandleRequest(
            string method,
            string rawTarget,
            Dictionary<string, string> headers,
            byte[] requestBody,
            NetworkStream stream)
        {
            lock (syncRoot)
            {
                lastRequestUtc = DateTime.UtcNow;
            }

            Uri target;
            try
            {
                target = new Uri("http://127.0.0.1" + rawTarget);
            }
            catch (UriFormatException)
            {
                WriteResponse(stream, 400, "Bad Request", "text/plain; charset=utf-8", Encoding.UTF8.GetBytes("Bad request."));
                return;
            }

            string path = target.AbsolutePath;

            // Azure Cloud Shell opens the Web preview at the port root without the
            // action token. Redirect that first navigation so the previewed page can
            // read and post setup state without asking the operator to copy the token.
            if (rootTokenRedirect &&
                (method == "GET" || method == "HEAD") &&
                (path.Length == 0 || string.Equals(path, "/", StringComparison.Ordinal) ||
                    string.Equals(path, "/index.html", StringComparison.OrdinalIgnoreCase)) &&
                string.IsNullOrEmpty(GetProvidedToken(target, headers)))
            {
                string redirectToken;
                lock (syncRoot)
                {
                    redirectToken = token;
                }
                if (redirectToken.Length > 0)
                {
                    WriteResponse(stream, 302, "Found", "text/plain; charset=utf-8", new byte[0],
                        "?token=" + Uri.EscapeDataString(redirectToken));
                    return;
                }
            }

            if (string.Equals(path, "/api/state", StringComparison.OrdinalIgnoreCase))
            {
                if (method != "GET")
                {
                    WriteResponse(stream, 405, "Method Not Allowed", "text/plain; charset=utf-8", Encoding.UTF8.GetBytes("Use GET."));
                    return;
                }
                if (!IsAuthorized(GetProvidedToken(target, headers)))
                {
                    WriteResponse(stream, 403, "Forbidden", "text/plain; charset=utf-8", Encoding.UTF8.GetBytes("Invalid setup token."));
                    return;
                }

                TouchHeartbeat();

                string state;
                long version;
                string currentDeviceCode;
                lock (syncRoot)
                {
                    state = stateJson;
                    version = stateVersion;
                    currentDeviceCode = deviceCode;
                }
                string payload = "{\"version\":" + version.ToString() +
                    ",\"state\":" + state +
                    ",\"deviceCode\":\"" + EscapeJsonString(currentDeviceCode) + "\"}";
                WriteResponse(stream, 200, "OK", "application/json; charset=utf-8", Encoding.UTF8.GetBytes(payload));
                return;
            }

            if (string.Equals(path, "/api/action", StringComparison.OrdinalIgnoreCase))
            {
                if (method != "POST")
                {
                    WriteResponse(stream, 405, "Method Not Allowed", "text/plain; charset=utf-8", Encoding.UTF8.GetBytes("Use POST."));
                    return;
                }
                if (!IsAuthorized(GetProvidedToken(target, headers)))
                {
                    WriteResponse(stream, 403, "Forbidden", "text/plain; charset=utf-8", Encoding.UTF8.GetBytes("Invalid setup token."));
                    return;
                }
                if (requestBody.Length > 16777216)
                {
                    WriteResponse(stream, 413, "Payload Too Large", "text/plain; charset=utf-8", Encoding.UTF8.GetBytes("Action too large."));
                    return;
                }

                EnqueueAction(Encoding.UTF8.GetString(requestBody));
                WriteResponse(stream, 200, "OK", "application/json; charset=utf-8", Encoding.UTF8.GetBytes("{\"ok\":true}"));
                return;
            }

            if (string.Equals(path, "/api/copilot/repository-root", StringComparison.OrdinalIgnoreCase))
            {
                if (method != "POST")
                {
                    WriteResponse(stream, 405, "Method Not Allowed", "text/plain; charset=utf-8", Encoding.UTF8.GetBytes("Use POST."));
                    return;
                }
                if (!IsAuthorized(GetProvidedToken(target, headers)))
                {
                    WriteResponse(stream, 403, "Forbidden", "text/plain; charset=utf-8", Encoding.UTF8.GetBytes("Invalid setup token."));
                    return;
                }
                string bridgeToken;
                string repositoryRoot;
                lock (syncRoot)
                {
                    bridgeToken = copilotRepositoryBridgeToken;
                    repositoryRoot = copilotRepositoryRoot;
                }
                string providedBridgeToken = "";
                headers.TryGetValue("X-Copilot-Bridge-Token", out providedBridgeToken);
                if (!TokensEqual(providedBridgeToken, bridgeToken))
                {
                    WriteResponse(stream, 403, "Forbidden", "text/plain; charset=utf-8", Encoding.UTF8.GetBytes("Invalid bridge token."));
                    return;
                }
                string payload = "{\"root\":\"" + EscapeJsonString(repositoryRoot) + "\"}";
                WriteResponse(stream, 200, "OK", "application/json; charset=utf-8", Encoding.UTF8.GetBytes(payload));
                return;
            }

            if (string.Equals(path, "/api/heartbeat", StringComparison.OrdinalIgnoreCase))
            {
                if (!IsAuthorized(GetProvidedToken(target, headers)))
                {
                    WriteResponse(stream, 403, "Forbidden", "text/plain; charset=utf-8", Encoding.UTF8.GetBytes("Invalid setup token."));
                    return;
                }
                WriteResponse(stream, 200, "OK", "application/json; charset=utf-8", Encoding.UTF8.GetBytes("{\"ok\":true}"));
                return;
            }

            // Launchers use this endpoint to stop a browser setup that is waiting for
            // an action. Stopping the listener releases WaitForAction so the script
            // can unwind instead of leaving a blocked pipeline behind.
            if (string.Equals(path, "/api/shutdown", StringComparison.OrdinalIgnoreCase))
            {
                if (method != "POST")
                {
                    WriteResponse(stream, 405, "Method Not Allowed", "text/plain; charset=utf-8", Encoding.UTF8.GetBytes("Use POST."));
                    return;
                }
                if (!IsAuthorized(GetProvidedToken(target, headers)))
                {
                    WriteResponse(stream, 403, "Forbidden", "text/plain; charset=utf-8", Encoding.UTF8.GetBytes("Invalid setup token."));
                    return;
                }
                WriteResponse(stream, 200, "OK", "application/json; charset=utf-8", Encoding.UTF8.GetBytes("{\"ok\":true}"));
                Stop();
                return;
            }

            if (method != "GET" && method != "HEAD")
            {
                WriteResponse(stream, 405, "Method Not Allowed", "text/plain; charset=utf-8", Encoding.UTF8.GetBytes("Use GET."));
                return;
            }

            if (string.Equals(path, "/", StringComparison.Ordinal) || string.Equals(path, "/index.html", StringComparison.OrdinalIgnoreCase))
            {
                path = "/index.html";
            }
            else if (string.Equals(path, "/favicon.ico", StringComparison.OrdinalIgnoreCase))
            {
                path = "/logo.png";
            }

            WebAsset asset;
            lock (syncRoot)
            {
                if (!assets.TryGetValue(path, out asset))
                {
                    asset = null;
                }
            }
            if (asset == null)
            {
                WriteResponse(stream, 404, "Not Found", "text/plain; charset=utf-8", Encoding.UTF8.GetBytes("Not found."));
                return;
            }

            WriteResponse(stream, 200, "OK", asset.ContentType, asset.Body);
        }

        private static bool ReadRequestHead(
            NetworkStream stream,
            out string method,
            out string rawTarget,
            out Dictionary<string, string> headers)
        {
            method = "";
            rawTarget = "";
            headers = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);

            string requestLine = ReadLine(stream);
            if (string.IsNullOrEmpty(requestLine))
            {
                return false;
            }
            string[] requestParts = requestLine.Split(' ');
            if (requestParts.Length < 2)
            {
                return false;
            }
            method = requestParts[0].ToUpperInvariant();
            rawTarget = requestParts[1];

            while (true)
            {
                string line = ReadLine(stream);
                if (line == null)
                {
                    return false;
                }
                if (line.Length == 0)
                {
                    break;
                }
                int colon = line.IndexOf(':');
                if (colon > 0)
                {
                    headers[line.Substring(0, colon).Trim()] = line.Substring(colon + 1).Trim();
                }
            }

            return true;
        }

        private static string ReadLine(NetworkStream stream)
        {
            MemoryStream buffer = new MemoryStream();
            while (buffer.Length < 8192)
            {
                int value = stream.ReadByte();
                if (value < 0)
                {
                    return null;
                }
                if (value == 10)
                {
                    byte[] bytes = buffer.ToArray();
                    int length = bytes.Length;
                    if (length > 0 && bytes[length - 1] == 13)
                    {
                        length--;
                    }
                    return Encoding.UTF8.GetString(bytes, 0, length);
                }
                buffer.WriteByte((byte)value);
            }
            return null;
        }

        private static byte[] ReadRequestBody(NetworkStream stream, Dictionary<string, string> headers)
        {
            string contentLengthText;
            if (!headers.TryGetValue("Content-Length", out contentLengthText))
            {
                return new byte[0];
            }
            int contentLength;
            if (!int.TryParse(contentLengthText, out contentLength) || contentLength <= 0)
            {
                return new byte[0];
            }
            if (contentLength > 16777216)
            {
                return null;
            }

            byte[] buffer = new byte[contentLength];
            int offset = 0;
            while (offset < contentLength)
            {
                int read = stream.Read(buffer, offset, contentLength - offset);
                if (read <= 0)
                {
                    break;
                }
                offset += read;
            }
            if (offset == contentLength)
            {
                return buffer;
            }
            byte[] partial = new byte[offset];
            Array.Copy(buffer, partial, offset);
            return partial;
        }

        private static void WriteResponse(
            NetworkStream stream,
            int statusCode,
            string reason,
            string contentType,
            byte[] body,
            string location = null)
        {
            StringBuilder header = new StringBuilder();
            header.Append("HTTP/1.1 ").Append(statusCode).Append(' ').Append(reason).Append("\r\n");
            if (!string.IsNullOrEmpty(location))
            {
                header.Append("Location: ").Append(location).Append("\r\n");
            }
            header.Append("Content-Type: ").Append(contentType).Append("\r\n");
            header.Append("Content-Length: ").Append(body.Length).Append("\r\n");
            header.Append("Cache-Control: no-store\r\n");
            header.Append("Connection: close\r\n");
            header.Append("X-Content-Type-Options: nosniff\r\n");
            header.Append("Referrer-Policy: no-referrer\r\n");
            header.Append("Content-Security-Policy: default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' data:; connect-src 'self'; base-uri 'none'; form-action 'none'\r\n");
            header.Append("\r\n");

            byte[] headerBytes = Encoding.ASCII.GetBytes(header.ToString());
            try
            {
                stream.Write(headerBytes, 0, headerBytes.Length);
                if (body.Length > 0)
                {
                    stream.Write(body, 0, body.Length);
                }
                stream.Flush();
            }
            catch (IOException)
            {
            }
        }

        private bool IsAuthorized(string providedToken)
        {
            string expectedToken;
            lock (syncRoot)
            {
                expectedToken = token;
            }
            return expectedToken.Length > 0 &&
                string.Equals(providedToken, expectedToken, StringComparison.Ordinal);
        }

        private static bool TokensEqual(string provided, string expected)
        {
            if (string.IsNullOrEmpty(provided) || string.IsNullOrEmpty(expected))
            {
                return false;
            }
            byte[] left = Encoding.UTF8.GetBytes(provided);
            byte[] right = Encoding.UTF8.GetBytes(expected);
            int difference = left.Length ^ right.Length;
            int length = Math.Min(left.Length, right.Length);
            for (int index = 0; index < length; index++)
            {
                difference |= left[index] ^ right[index];
            }
            return difference == 0;
        }

        private static string GetProvidedToken(Uri target, Dictionary<string, string> headers)
        {
            string headerValue;
            if (headers.TryGetValue("X-Setup-Token", out headerValue) && !string.IsNullOrEmpty(headerValue))
            {
                return headerValue;
            }
            return GetQueryValue(target, "token");
        }

        private static string GetQueryValue(Uri target, string name)
        {
            string query = target.Query;
            if (query.StartsWith("?", StringComparison.Ordinal))
            {
                query = query.Substring(1);
            }
            if (query.Length == 0)
            {
                return "";
            }

            string[] pairs = query.Split('&');
            foreach (string pair in pairs)
            {
                int equalsIndex = pair.IndexOf('=');
                string rawKey = equalsIndex >= 0 ? pair.Substring(0, equalsIndex) : pair;
                if (string.Equals(Uri.UnescapeDataString(rawKey), name, StringComparison.OrdinalIgnoreCase))
                {
                    return equalsIndex >= 0
                        ? Uri.UnescapeDataString(pair.Substring(equalsIndex + 1).Replace("+", " "))
                        : "";
                }
            }
            return "";
        }

        private static string NormalizePath(string path)
        {
            if (string.IsNullOrEmpty(path))
            {
                return "/";
            }
            return path.StartsWith("/", StringComparison.Ordinal) ? path : "/" + path;
        }

        private static string EscapeJsonString(string value)
        {
            if (string.IsNullOrEmpty(value))
            {
                return "";
            }

            StringBuilder builder = new StringBuilder(value.Length + 8);
            foreach (char character in value)
            {
                switch (character)
                {
                    case '"':
                        builder.Append("\\\"");
                        break;
                    case '\\':
                        builder.Append("\\\\");
                        break;
                    case '\b':
                        builder.Append("\\b");
                        break;
                    case '\f':
                        builder.Append("\\f");
                        break;
                    case '\n':
                        builder.Append("\\n");
                        break;
                    case '\r':
                        builder.Append("\\r");
                        break;
                    case '\t':
                        builder.Append("\\t");
                        break;
                    default:
                        if (character < ' ')
                        {
                            builder.Append("\\u").Append(((int)character).ToString("x4"));
                        }
                        else
                        {
                            builder.Append(character);
                        }
                        break;
                }
            }
            return builder.ToString();
        }
    }
}

'@

    Add-Type -TypeDefinition $source -Language CSharp -ErrorAction Stop
    $serverType = ([System.Management.Automation.PSTypeName]$typeName).Type
    if ($null -eq $serverType) {
        throw 'Could not load the ALM4Dataverse setup web host type.'
    }

    return $serverType
}

function Get-SetupWebHost {
    # Returns the active browser host context, or null when console setup is running.
    [CmdletBinding()]
    param()

    return (Get-Variable -Name 'SetupWebHost' -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
}

function Test-SetupCloudShell {
    <#
    .SYNOPSIS
        Reports whether setup is running in Azure Cloud Shell.
    .DESCRIPTION
        Cloud Shell starts setup inside its container, so it has no local browser to
        launch. Its Web preview menu can expose a loopback port to the operator's
        browser, which lets the browser setup run instead of forcing the console.
        ACC_CLOUD is set by Cloud Shell; AZUREPS_HOST_ENVIRONMENT identifies the
        Cloud Shell PowerShell host.
    .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    return (-not [string]::IsNullOrWhiteSpace([string]$env:ACC_CLOUD)) -or
        ([string]$env:AZUREPS_HOST_ENVIRONMENT -match 'CloudShell')
}

function Test-SetupDevContainer {
    <#
    .SYNOPSIS
        Reports whether setup is running in a VS Code development container.
    .DESCRIPTION
        A development container has no browser of its own, but VS Code forwards the
        setup port to the operator's machine, which lets the browser setup run instead
        of forcing the console. Newer Dev Containers set REMOTE_CONTAINERS; older
        versions set the IPC, socket or session markers instead, and GitHub Codespaces
        sets CODESPACES.
    .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    foreach ($name in @(
            'REMOTE_CONTAINERS'
            'REMOTE_CONTAINERS_IPC'
            'REMOTE_CONTAINERS_SOCKETS'
            'VSCODE_REMOTE_CONTAINERS_SESSION'
            'CODESPACES'
        )) {
        if (-not [string]::IsNullOrWhiteSpace([Environment]::GetEnvironmentVariable($name))) {
            return $true
        }
    }

    return $false
}

function Get-SetupBrowserAccessMode {
    <#
    .SYNOPSIS
        Returns how the setup page reaches the operator's browser.
    .DESCRIPTION
        Local means this host launches or displays its own browser. CloudShell uses the
        Cloud Shell Web preview menu. DevContainer uses the VS Code port forwarding
        panel. The two forwarded modes never launch a browser and let the port root
        redirect to the action token, because the forwarded address starts without it.
    .OUTPUTS
        System.String
        Local, CloudShell or DevContainer.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    if (Test-SetupCloudShell) {
        return 'CloudShell'
    }
    if (Test-SetupDevContainer) {
        return 'DevContainer'
    }
    return 'Local'
}

function Get-SetupCloudShellPort {
    <#
    .SYNOPSIS
        Chooses a free loopback port that the Azure Cloud Shell Web preview exposes.
    .DESCRIPTION
        The Web preview menu accepts ports 1025-8079 and 8091-49151, so an
        operating-system-assigned ephemeral port can fall outside it. Returns the
        first free candidate, or zero when every candidate is in use so the caller can
        fail instead of printing a port the Web preview menu rejects.
    .OUTPUTS
        System.Int32
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param()

    foreach ($candidate in @(8000..8079) + @(8091..8290)) {
        $probe = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, $candidate)
        try {
            $probe.Start()
            return $candidate
        }
        catch {
            # Another process holds this port; try the next candidate.
            Write-Verbose "Port $candidate is already in use: $($_.Exception.Message)"
        }
        finally {
            $probe.Stop()
        }
    }

    return 0
}

function Get-SetupDevContainerPort {
    <#
    .SYNOPSIS
        Returns the loopback port forwarded by the repository development container.
    .DESCRIPTION
        The repository dev container forwards this port, so setup uses a known address
        instead of relying on auto-detection of an operating-system-assigned port.
        Keep the value aligned with the forwardPorts entry in
        .devcontainer/devcontainer.json; SetupWeb.Tests.ps1 enforces it.
    .OUTPUTS
        System.Int32
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param()

    return 8000
}

function Get-SetupBrowserModeLimitation {
    <#
    .SYNOPSIS
        Returns why the browser setup cannot run in this session, or an empty string.
    .DESCRIPTION
        The browser setup needs a page that an operator can see and click. A remote
        shell without a local display cannot reach it, and an unattended run has
        nobody to answer it. Azure Cloud Shell and development containers keep the
        browser setup by forwarding its loopback port, so they are not limitations.
        Setup keeps working in the console in each remaining case.
    .PARAMETER Unattended
        The run publishes without prompting, as with a Commit or PreviewOnly publish.
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][switch]$Unattended
    )

    if ($Unattended) {
        return 'This run publishes without prompts, so setup continues in the console.'
    }

    if ((Get-SetupBrowserAccessMode) -ne 'Local') {
        return ''
    }

    $isRemoteSession = @(@(
            $env:SSH_CONNECTION
            $env:SSH_CLIENT
            $env:SSH_TTY
        ) | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
    if ($isRemoteSession.Count -gt 0) {
        # A remote Unix shell can still reach a local display through X or Wayland
        # forwarding; Windows and macOS shells have no desktop session over SSH.
        $hasLocalDisplay = -not [string]::IsNullOrWhiteSpace([string]$env:DISPLAY) -or
            -not [string]::IsNullOrWhiteSpace([string]$env:WAYLAND_DISPLAY)
        if ($IsWindows -or $IsMacOS -or -not $hasLocalDisplay) {
            return 'This remote session has no local browser, so setup continues in the console.'
        }
    }

    return ''
}

function Resolve-SetupInterfaceMode {
    <#
    .SYNOPSIS
        Chooses the browser or console setup experience for this run.
    .DESCRIPTION
        The browser setup is the default. Console forces the console menu, and the Web
        switch remains accepted because the browser setup is already the default.
        Environments that cannot show the browser page fall back to the console with a
        reason the caller can display. Azure Cloud Shell and development containers
        report their access mode so the caller can forward the loopback port.
    .PARAMETER Console
        Forces the console menu.
    .PARAMETER Web
        Deprecated switch, accepted so existing invocations keep working.
    .PARAMETER Unattended
        The run publishes without prompting, so it cannot use the browser setup.
    .OUTPUTS
        PSCustomObject with Mode, Reason and BrowserAccess properties.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()][switch]$Console,
        [Parameter()][switch]$Web,
        [Parameter()][switch]$Unattended
    )

    if ($Console -and $Web) {
        throw 'Console cannot be combined with the deprecated Web switch.'
    }

    if ($Console) {
        return [pscustomobject]@{ Mode = 'Console'; Reason = ''; BrowserAccess = 'Local' }
    }

    $limitation = Get-SetupBrowserModeLimitation -Unattended:$Unattended
    if (-not [string]::IsNullOrWhiteSpace($limitation)) {
        return [pscustomobject]@{ Mode = 'Console'; Reason = $limitation; BrowserAccess = 'Local' }
    }

    return [pscustomobject]@{ Mode = 'Web'; Reason = ''; BrowserAccess = (Get-SetupBrowserAccessMode) }
}

function Register-SetupLauncherTerminalState {
    # Records the terminal handshake values once; later state publishes keep them.
    [CmdletBinding()]
    param(
        [Parameter()][switch]$Finished,
        [Parameter()][switch]$Cancelled,
        [Parameter()][AllowEmptyString()][string]$ErrorMessage,
        [Parameter()]$Result
    )

    $script:SetupLauncherTerminalState = @{
        Finished  = [bool]$Finished
        Cancelled = [bool]$Cancelled
        Error     = $ErrorMessage
        Result    = $Result
    }
}

function Get-SetupLauncherProviderKey {
    # Maps the display provider used by setup to the contract's provider key.
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Provider)

    if ($Provider -eq 'Azure DevOps') {
        return 'azdo'
    }
    return 'github'
}

function Get-SetupLauncherCompletionResult {
    # Builds the result object written to the handshake after a successful setup.
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param()

    $webHost = Get-SetupWebHost
    $prompt = Get-Variable -Name 'SetupWebPrompt' -Scope Script -ValueOnly -ErrorAction SilentlyContinue
    $summary = $null
    if ($null -ne $prompt) {
        $values = @()
        foreach ($item in @($prompt.summary)) {
            if ($null -eq $item) {
                continue
            }
            $label = [string](Get-OptionalObjectPropertyValue -InputObject $item -PropertyName 'label')
            $value = [string](Get-OptionalObjectPropertyValue -InputObject $item -PropertyName 'value')
            if (-not [string]::IsNullOrWhiteSpace($label)) {
                $values += "$label`: $value"
            }
            elseif (-not [string]::IsNullOrWhiteSpace($value)) {
                $values += $value
            }
        }
        if ($values.Count -gt 0) {
            $summary = $values -join '; '
        }
        elseif (-not [string]::IsNullOrWhiteSpace([string]$prompt.heading)) {
            $summary = [string]$prompt.heading
        }
    }
    if ($null -ne $summary -and $summary.Length -gt 2000) {
        $summary = $summary.Substring(0, 2000)
    }

    return [ordered]@{
        repositoryUrl = if ($null -ne $webHost -and -not [string]::IsNullOrWhiteSpace([string]$webHost.RepositoryUrl)) { [string]$webHost.RepositoryUrl } else { $null }
        provider      = if ($null -ne $webHost) { Get-SetupLauncherProviderKey -Provider ([string]$webHost.Provider) } else { $null }
        applied       = $true
        summary       = if ([string]::IsNullOrWhiteSpace($summary)) { $null } else { $summary }
    }
}

function Get-SetupLauncherStopState {
    # Classifies the final stop screen as a cancellation or a stopped/failed run.
    [CmdletBinding()]
    param()

    $prompt = Get-Variable -Name 'SetupWebPrompt' -Scope Script -ValueOnly -ErrorAction SilentlyContinue
    $title = if ($null -ne $prompt) { [string]$prompt.title } else { '' }
    $message = if ($null -ne $prompt) { [string]$prompt.message } else { '' }
    $cancelled = $title -match '(?i)cancel'
    $errorMessage = if ($cancelled) {
        $null
    }
    elseif (-not [string]::IsNullOrWhiteSpace($message)) {
        $message
    }
    elseif (-not [string]::IsNullOrWhiteSpace($title)) {
        $title
    }
    else {
        'Setup stopped before it finished.'
    }

    return [pscustomobject]@{
        Cancelled = $cancelled
        Error     = $errorMessage
    }
}

function Set-SetupPrivateFilePermission {
    # Restricts a file to the current user on Windows and Unix-like hosts.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Mandatory internal step in an atomic private-file write; confirmation would break the security guarantee.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)

    if ($PSVersionTable.PSEdition -eq 'Desktop' -or $IsWindows) {
        $acl = New-Object System.Security.AccessControl.FileSecurity
        $acl.SetAccessRuleProtection($true, $false)
        $rule = New-Object System.Security.AccessControl.FileSystemAccessRule(
            [System.Security.Principal.WindowsIdentity]::GetCurrent().Name,
            'FullControl',
            'Allow')
        $acl.AddAccessRule($rule)
        Set-Acl -LiteralPath $Path -AclObject $acl -ErrorAction Stop
        return
    }

    # SetUnixFileMode needs .NET 7, while setup supports PowerShell 7.2 on .NET 6.
    $chmod = @('/bin/chmod', '/usr/bin/chmod') |
        Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } |
        Select-Object -First 1
    if ([string]::IsNullOrWhiteSpace($chmod)) {
        throw 'chmod was not found, so the launcher file cannot be made user-only.'
    }
    & $chmod '600' $Path
    if ($LASTEXITCODE -ne 0) {
        throw "chmod could not make '$Path' user-only."
    }
}

function New-SetupPrivateFile {
    <#
    .SYNOPSIS
        Creates an empty file with user-only permissions before anything is written.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Mandatory internal step in an atomic private-file write; confirmation would break the security guarantee.')]
    [CmdletBinding()]
    [OutputType([System.IO.FileStream])]
    param([Parameter(Mandatory)][string]$Path)

    $directory = [System.IO.Path]::GetDirectoryName($Path)
    if (-not [string]::IsNullOrWhiteSpace($directory)) {
        [System.IO.Directory]::CreateDirectory($directory) | Out-Null
    }

    $stream = [System.IO.File]::Open(
        $Path,
        [System.IO.FileMode]::CreateNew,
        [System.IO.FileAccess]::Write,
        [System.IO.FileShare]::None)
    try {
        Set-SetupPrivateFilePermission -Path $Path
    }
    catch {
        $stream.Dispose()
        Remove-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
        throw
    }
    return $stream
}

function Write-SetupLauncherHandshake {
    <#
    .SYNOPSIS
        Writes the launcher handshake beside the working directory.
    .DESCRIPTION
        The handshake lets a launcher attach to the browser setup without copying the
        tokenized URL. It is updated on state changes and throttled while setup is idle.
        A terminal write clears the loopback token and URL and records the result or
        the stop reason. Writes are atomic and the file is user-only.

        The sibling setup-host.heartbeat file is touched by the loopback server while
        it is alive; launchers use it to distinguish an idle prompt from a dead host.
    .PARAMETER Force
        Writes even when the regular throttle would skip this call.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][switch]$Force
    )

    $webHost = Get-SetupWebHost
    if ($null -eq $webHost -or [bool]$webHost.NoLauncherHandshake) {
        return
    }

    $terminal = Get-Variable -Name 'SetupLauncherTerminalState' -Scope Script -ValueOnly -ErrorAction SilentlyContinue
    $finished = $false
    $cancelled = $false
    $errorMessage = $null
    $result = $null
    if ($null -ne $terminal) {
        $finished = [bool]$terminal.Finished
        $cancelled = [bool]$terminal.Cancelled
        $errorMessage = if ([string]::IsNullOrWhiteSpace([string]$terminal.Error)) { $null } else { [string]$terminal.Error }
        $result = $terminal.Result
    }

    $stopped = $finished -or $cancelled -or (-not [string]::IsNullOrWhiteSpace($errorMessage))
    $now = [DateTimeOffset]::UtcNow
    $lastWrite = Get-Variable -Name 'SetupLauncherLastHandshakeWrite' -Scope Script -ValueOnly -ErrorAction SilentlyContinue
    if (-not $Force -and -not $stopped -and $null -ne $lastWrite -and ($now - $lastWrite).TotalSeconds -lt 5) {
        return
    }
    $payload = [ordered]@{
        schemaVersion         = 1
        product               = 'ALM4Dataverse'
        provider              = Get-SetupLauncherProviderKey -Provider ([string]$webHost.Provider)
        setupVersion          = [string]$webHost.Version
        sharedRef             = [string]$webHost.Reference
        sharedRepository      = if ($webHost.PSObject.Properties.Name -contains 'DocumentationRepository') { [string]$webHost.DocumentationRepository } else { '' }
        browserAccess         = [string]$webHost.BrowserAccess
        url                   = if ($stopped) { '' } else { [string]$webHost.Url }
        token                 = if ($stopped) { '' } else { [string]$webHost.Token }
        port                  = [int]$webHost.Port
        pid                   = $PID
        workingDirectory      = [string]$webHost.WorkingDirectory
        applicationRepository = if ([string]::IsNullOrWhiteSpace([string]$webHost.Repository)) { $null } else { [string]$webHost.Repository }
        startedAt             = [string]$webHost.StartedAt
        updatedAt             = $now.ToString('o')
        finished              = $finished
        cancelled             = $cancelled
        error                 = $errorMessage
        result                = if ($finished) { $result } else { $null }
    }

    $stateDirectory = [string]$webHost.StateDirectory
    $path = Join-Path $stateDirectory 'setup-host.json'
    $temp = "$path.$([guid]::NewGuid().ToString('N')).tmp"
    try {
        $json = ConvertTo-Json -InputObject $payload -Depth 8
        $bytes = [System.Text.UTF8Encoding]::new($false).GetBytes($json)
        $stream = New-SetupPrivateFile -Path $temp
        try {
            $stream.Write($bytes, 0, $bytes.Length)
        }
        finally {
            $stream.Dispose()
        }

        for ($attempt = 0; $attempt -lt 5; $attempt++) {
            try {
                if (Test-Path -LiteralPath $path) {
                    if ($PSVersionTable.PSEdition -eq 'Desktop') {
                        [System.IO.File]::Replace($temp, $path, $null)
                    }
                    else {
                        [System.IO.File]::Move($temp, $path, $true)
                    }
                }
                else {
                    [System.IO.File]::Move($temp, $path)
                }
                break
            }
            catch {
                if ($attempt -eq 4) {
                    throw
                }
                Start-Sleep -Milliseconds 50
            }
        }

        $script:SetupLauncherLastHandshakeWrite = $now
        if ($stopped) {
            $heartbeatPath = [string]$webHost.HeartbeatPath
            if (-not [string]::IsNullOrWhiteSpace($heartbeatPath)) {
                Remove-Item -LiteralPath $heartbeatPath -Force -ErrorAction SilentlyContinue
            }
        }
    }
    catch {
        Write-Verbose "Could not write the setup launcher handshake: $($_.Exception.Message)"
        if (Test-Path -LiteralPath $temp) {
            Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue
        }
    }
}

function Get-SetupRemoteBrowserHostName {
    [CmdletBinding()]
    [OutputType([string])]
    param()

    try {
        $hostEntry = [System.Net.Dns]::GetHostEntry([System.Net.Dns]::GetHostName())
        $address = $hostEntry.AddressList |
            Where-Object {
                $_.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork -and
                -not $_.ToString().StartsWith('127.') -and
                -not $_.ToString().StartsWith('169.254.')
            } |
            Select-Object -First 1
        if ($address) {
            return [string]$address
        }
    }
    catch {
        Write-Verbose "Could not determine a non-loopback browser address: $($_.Exception.Message)"
    }

    return '127.0.0.1'
}

function Initialize-SetupWebHost {
    <#
    .SYNOPSIS
        Starts the local browser setup host and installs web UI overrides.
    .DESCRIPTION
        The listener binds to loopback only by default and uses a random action token. Assets come
        from the embedded copy so released single-file installers work without adjacent
        files. The browser is opened unless NoBrowser is set; failure to launch a browser
        leaves the printed URL available for manual entry. A second call returns the
        existing host rather than starting another listener.
        In Azure Cloud Shell and development containers the browser is never launched,
        setup prints how to reach the forwarded port, and the host redirects the port
        root to the tokenized URL because the forwarded address starts without the
        action token. Direct remote HTTP connections are disabled; use the platform's
        authenticated encrypted port forwarding instead.
    .PARAMETER Provider
        Display name for the provider-specific setup flow.
    .PARAMETER ProductVersion
        Version shown beside the logo. Development source runs may show Development.
    .PARAMETER Title
        Browser page title and setup heading.
    .PARAMETER Reference
        Shared-code ref shown in the UI and used for documentation links.
    .PARAMETER DocumentationRepository
        GitHub owner/repository used for documentation links. Invalid values fall back to
        the public ALM4Dataverse repository; the application repository is published separately.
    .PARAMETER DefaultHelpDocRelativePath
        Documentation path used when a prompt has no more specific page.
    .PARAMETER Port
        Optional fixed loopback port; zero chooses an available port, one that the
        Cloud Shell Web preview accepts when BrowserAccess is CloudShell, or the
        pre-forwarded development container port when BrowserAccess is DevContainer.
        Cloud Shell setup fails rather than print a port the Web preview menu will
        reject.
    .PARAMETER NoBrowser
        Starts the host without launching a browser, for tests and remote sessions.
    .PARAMETER AllowRemoteConnections
        Retained for compatibility but rejected. Direct remote HTTP exposes the setup
        token without transport encryption; use authenticated encrypted port forwarding.
    .PARAMETER RemoteAddress
        IPv4 address previously advertised for direct remote access. Direct remote
        connections are disabled, so this parameter is not supported.
    .PARAMETER BrowserAccess
        How the operator reaches the page. Local launches or prints a local URL,
        CloudShell publishes Web preview instructions, and DevContainer publishes VS
        Code port forwarding instructions. The forwarded modes also enable the port
        root redirect to the action token.
    .PARAMETER LauncherWorkingDirectory
        Folder that receives the launcher handshake and heartbeat. Defaults to the
        current directory. Launchers use the handshake to attach to the wizard.
    .PARAMETER NoLauncherHandshake
        Skips the launcher handshake and heartbeat. Use it for tests and screenshot
        captures that must not write launcher artifacts.
    .OUTPUTS
        PSCustomObject with Server, Port, Token, Url, Provider, Title and Version.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][ValidateSet('Azure DevOps', 'GitHub')][string]$Provider,
        [Parameter()][string]$ProductVersion = 'Development',
        [Parameter()][string]$Title = 'ALM4Dataverse setup',
        [Parameter()][string]$Reference = 'stable',
        [Parameter()][Alias('Repository', 'SharedRepository')][string]$DocumentationRepository,
        [Parameter()][string]$DefaultHelpDocRelativePath,
        [Parameter()][ValidateRange(0, 65535)][int]$Port = 0,
        [Parameter()][switch]$NoBrowser,
        [Parameter()][ValidateSet('Local', 'CloudShell', 'DevContainer')][string]$BrowserAccess = 'Local',
        [Parameter()][string]$LauncherWorkingDirectory,
        [Parameter()][switch]$NoLauncherHandshake,
        [Parameter()][switch]$AllowRemoteConnections,
        [Parameter()][string]$RemoteAddress
    )

    if ($AllowRemoteConnections) {
        if (-not [string]::IsNullOrWhiteSpace($RemoteAddress)) {
            $parsedAddress = $null
            if (-not [System.Net.IPAddress]::TryParse($RemoteAddress.Trim(), [ref]$parsedAddress) -or
                $parsedAddress.AddressFamily -ne [System.Net.Sockets.AddressFamily]::InterNetwork) {
                throw "RemoteAddress '$RemoteAddress' must be a valid IPv4 address."
            }
        }
        throw 'Direct remote HTTP browser setup is disabled because it exposes the setup token without encryption. Use Azure Cloud Shell Web preview or VS Code port forwarding instead.'
    }

    $existingWebHost = Get-SetupWebHost
    if ($null -ne $existingWebHost) {
        return $existingWebHost
    }

    $forwardedBrowser = $BrowserAccess -ne 'Local'
    if ($BrowserAccess -eq 'CloudShell' -and $Port -eq 0) {
        $Port = Get-SetupCloudShellPort
        if ($Port -eq 0) {
            throw 'No free loopback port is available in the range that Azure Cloud Shell Web preview accepts.'
        }
    }
    elseif ($BrowserAccess -eq 'DevContainer' -and $Port -eq 0) {
        $Port = Get-SetupDevContainerPort
    }

    $serverType = Get-SetupWebServerType
    $server = [System.Activator]::CreateInstance($serverType)
    try {
        $server.Start($Port, $false)
    }
    catch {
        throw "Could not start the local setup web server on port $Port. $($_.Exception.Message)"
    }

    $token = [guid]::NewGuid().ToString('N')
    $server.SetToken($token)
    if (Get-Command Get-SetupCopilotRepositoryRoot -ErrorAction SilentlyContinue) {
        $server.SetCopilotRepositoryRoot((Get-SetupCopilotRepositoryRoot))
    }
    if ($forwardedBrowser) {
        $server.SetRootTokenRedirect($true)
    }
    $server.SetAsset('/index.html', 'text/html; charset=utf-8', (Get-SetupWebUiAsset -Name 'index.html'))
    $server.SetAsset('/app.css', 'text/css; charset=utf-8', (Get-SetupWebUiAsset -Name 'app.css'))
    $server.SetAsset('/app.js', 'application/javascript; charset=utf-8', (Get-SetupWebUiAsset -Name 'app.js'))
    $server.SetBinaryAsset('/logo.png', 'image/png', (Get-SetupWebLogo))

    $hostName = '127.0.0.1'
    $url = "http://$hostName`:$($server.Port)/?token=$token"
    $launcherDirectory = if (-not [string]::IsNullOrWhiteSpace($LauncherWorkingDirectory)) {
        $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($LauncherWorkingDirectory)
    }
    else {
        (Get-Location).Path
    }
    $stateDirectory = Join-Path $launcherDirectory '.alm4dataverse'
    $heartbeatPath = Join-Path $stateDirectory 'setup-host.heartbeat'
    $handshakeEnabled = -not $NoLauncherHandshake
    if ($handshakeEnabled) {
        try {
            [System.IO.Directory]::CreateDirectory($stateDirectory) | Out-Null
            $server.SetHeartbeatPath($heartbeatPath)
        }
        catch {
            # The optional launcher handshake must not disable browser setup.
            $handshakeEnabled = $false
            $stateDirectory = ''
            $heartbeatPath = ''
            Write-Warning "The launcher handshake folder could not be created: $($_.Exception.Message) Continuing without launcher discovery."
        }
    }
    if ($PSBoundParameters.ContainsKey('DocumentationRepository')) {
        Set-Alm4DataverseDocumentationSource -Repository $DocumentationRepository -Ref $Reference
    }
    else {
        Set-Alm4DataverseDocumentationSource -Ref $Reference
    }

    $webHost = [pscustomobject]@{
        Server               = $server
        Port                 = [int]$server.Port
        Token                = $token
        Url                  = $url
        Provider             = $Provider
        Title                = $Title
        Version              = $ProductVersion
        Reference            = $Reference
        DocumentationRepository = Get-Alm4DataverseDocumentationRepository
        Repository           = ''
        RepositoryUrl        = ''
        BrowserAccess        = [string]$BrowserAccess
        WorkingDirectory     = [string]$launcherDirectory
        StateDirectory       = [string]$stateDirectory
        HeartbeatPath        = if ($handshakeEnabled) { [string]$heartbeatPath } else { '' }
        StartedAt            = [DateTimeOffset]::UtcNow.ToString('o')
        NoLauncherHandshake  = -not $handshakeEnabled
    }

    $script:SetupWebHost = $webHost
    Remove-Variable -Name 'SetupLauncherTerminalState' -Scope Script -ErrorAction SilentlyContinue
    Remove-Variable -Name 'SetupLauncherLastHandshakeWrite' -Scope Script -ErrorAction SilentlyContinue
    $script:SetupWebActivity = [System.Collections.Generic.List[object]]::new()
    $script:SetupWebPrompt = $null
    $script:SetupWebWizard = $null
    $script:SetupWebBusy = 'Preparing setup...'
    $script:SetupWebInteractiveVersion = 0
    $script:SetupWebSection = 'Starting setup'
    $script:SetupWebFinished = $false
    $script:SetupWebPendingBlocks = @()
    $script:SetupWebPendingGuidance = $null
    $script:SetupWebLastPublish = [datetime]::MinValue
    $script:SetupWebCaptureBlocks = $null
    if (-not [string]::IsNullOrWhiteSpace($DefaultHelpDocRelativePath)) {
        $script:SetupDefaultHelpDocRelativePath = $DefaultHelpDocRelativePath
    }

    Enable-SetupWebOverride
    Add-SetupWebActivity -Text "Started $Provider setup in the browser." -Tone 'success'
    Publish-SetupWebState -Force
    Write-SetupLauncherHandshake -Force

    if ($BrowserAccess -eq 'CloudShell') {
        Microsoft.PowerShell.Utility\Write-Host "ALM4Dataverse setup is ready in Azure Cloud Shell on port $($webHost.Port)." -ForegroundColor Green
        Microsoft.PowerShell.Utility\Write-Host "  1. Select 'Web preview' in the Cloud Shell toolbar." -ForegroundColor Yellow
        Microsoft.PowerShell.Utility\Write-Host "  2. Enter port $($webHost.Port) and select 'Open and browse'." -ForegroundColor Yellow
        Microsoft.PowerShell.Utility\Write-Host 'The setup page opens in the new browser tab.' -ForegroundColor Yellow
        Microsoft.PowerShell.Utility\Write-Host 'Stop setup and run it with -Console to use the console menu instead.' -ForegroundColor DarkGray
        Microsoft.PowerShell.Utility\Write-Host 'Keep this window open while you complete setup. Press Ctrl+C to stop.' -ForegroundColor DarkGray
    }

    elseif ($BrowserAccess -eq 'DevContainer') {
        Microsoft.PowerShell.Utility\Write-Host "ALM4Dataverse setup is ready in the development container on port $($webHost.Port)." -ForegroundColor Green
        Microsoft.PowerShell.Utility\Write-Host "  1. In the VS Code Ports panel, check that port $($webHost.Port) is forwarded." -ForegroundColor Yellow
        Microsoft.PowerShell.Utility\Write-Host "  2. Open the forwarded address in your browser, usually http://localhost:$($webHost.Port)." -ForegroundColor Yellow
        Microsoft.PowerShell.Utility\Write-Host 'Stop setup and run it with -Console to use the console menu instead.' -ForegroundColor DarkGray
        Microsoft.PowerShell.Utility\Write-Host 'Keep this window open while you complete setup. Press Ctrl+C to stop.' -ForegroundColor DarkGray
    }
    else {
        Microsoft.PowerShell.Utility\Write-Host "ALM4Dataverse setup is available at: $url" -ForegroundColor Green
        Microsoft.PowerShell.Utility\Write-Host 'Keep this window open while you complete setup. Press Ctrl+C to stop.' -ForegroundColor DarkGray
    }

    if (-not $NoBrowser -and -not $forwardedBrowser) {
        if (-not (Open-SetupWebBrowser -Url $url)) {
            Microsoft.PowerShell.Utility\Write-Host 'Could not launch a browser automatically. Open the URL above on this machine.' -ForegroundColor Yellow
        }
    }

    return $webHost
}

function Close-SetupWebHost {
    <#
    .SYNOPSIS
        Stops the local browser setup host and clears its script-scope state.
    .DESCRIPTION
        Safe to call more than once and safe when browser mode was never enabled.
    #>
    [CmdletBinding()]
    param()

    if (Get-Command Stop-SetupCopilotMcpHttpServer -CommandType Function -ErrorAction SilentlyContinue) {
        Stop-SetupCopilotMcpHttpServer
    }
    if (Get-Command Stop-SetupCopilotSidecar -CommandType Function -ErrorAction SilentlyContinue) {
        Stop-SetupCopilotSidecar
    }
    $webHost = Get-SetupWebHost
    if ($null -ne $webHost) {
        if (-not [bool]$webHost.NoLauncherHandshake) {
            $terminal = Get-Variable -Name 'SetupLauncherTerminalState' -Scope Script -ValueOnly -ErrorAction SilentlyContinue
            if ($null -eq $terminal) {
                $prompt = Get-Variable -Name 'SetupWebPrompt' -Scope Script -ValueOnly -ErrorAction SilentlyContinue
                if ($script:SetupWebFinished -and $null -ne $prompt -and [string]$prompt.kind -eq 'complete') {
                    Register-SetupLauncherTerminalState -Finished -Result (Get-SetupLauncherCompletionResult)
                }
                elseif ($script:SetupWebFinished -and $null -ne $prompt -and [string]$prompt.kind -eq 'stopped') {
                    $launcherStopState = Get-SetupLauncherStopState
                    Register-SetupLauncherTerminalState -Cancelled:$launcherStopState.Cancelled -ErrorMessage $launcherStopState.Error
                }
                else {
                    Register-SetupLauncherTerminalState -Cancelled -ErrorMessage 'Setup closed before it finished.'
                }
            }
            Write-SetupLauncherHandshake -Force
            if (-not [string]::IsNullOrWhiteSpace([string]$webHost.HeartbeatPath)) {
                Remove-Item -LiteralPath ([string]$webHost.HeartbeatPath) -Force -ErrorAction SilentlyContinue
            }
        }

        try {
            $webHost.Server.Stop()
        }
        catch {
            Write-Verbose "Could not stop the setup web server cleanly: $($_.Exception.Message)"
        }
    }

    Remove-Variable -Name 'SetupWebHost' -Scope Script -ErrorAction SilentlyContinue
    Remove-Variable -Name 'SetupLauncherTerminalState' -Scope Script -ErrorAction SilentlyContinue
    Remove-Variable -Name 'SetupLauncherLastHandshakeWrite' -Scope Script -ErrorAction SilentlyContinue
}

function Open-SetupWebBrowser {
    <#
    .SYNOPSIS
        Opens one URL with the platform browser launcher.
    .DESCRIPTION
        Returns false when no launcher succeeds so callers can print the URL instead.
        Launch failures are non-fatal and never terminate setup.
    .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$Url
    )

    try {
        if ($env:OS -eq 'Windows_NT') {
            Start-Process -FilePath $Url -ErrorAction Stop
            return $true
        }

        $uname = Get-Command -Name 'uname' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($uname -and ((& $uname.Source -s) -eq 'Darwin')) {
            Start-Process -FilePath 'open' -ArgumentList @($Url) -ErrorAction Stop
            return $true
        }

        foreach ($launcherName in @('xdg-open', 'gio', 'sensible-browser')) {
            $launcher = Get-Command -Name $launcherName -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($null -eq $launcher) {
                continue
            }

            $arguments = if ($launcherName -eq 'gio') { @('open', $Url) } else { @($Url) }
            Start-Process -FilePath $launcher.Source -ArgumentList $arguments -ErrorAction Stop
            return $true
        }
    }
    catch {
        Write-Verbose "Browser launch failed: $($_.Exception.Message)"
    }

    return $false
}

function Publish-SetupWebIdentity {
    <#
    .SYNOPSIS
        Updates the browser header metadata after release values are resolved.
    .PARAMETER ProductVersion
        Version shown beside the logo.
    .PARAMETER Reference
        Shared-code ref used by the UI and documentation links.
    .PARAMETER Repository
        GitHub owner/repository used for documentation links. Alias of
        DocumentationRepository; it does not replace the application repository chip.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][string]$ProductVersion,
        [Parameter()][string]$Reference,
        [Parameter()][Alias('DocumentationRepository', 'SharedRepository')][string]$Repository
    )

    if (-not [string]::IsNullOrWhiteSpace($Reference) -or -not [string]::IsNullOrWhiteSpace($Repository)) {
        $sourceParameters = @{}
        if (-not [string]::IsNullOrWhiteSpace($Reference)) {
            $sourceParameters['Ref'] = $Reference
        }
        if (-not [string]::IsNullOrWhiteSpace($Repository)) {
            $sourceParameters['Repository'] = $Repository
        }
        Set-Alm4DataverseDocumentationSource @sourceParameters
    }

    $webHost = Get-SetupWebHost
    if ($null -eq $webHost) {
        return
    }
    if (-not [string]::IsNullOrWhiteSpace($ProductVersion)) {
        $webHost.Version = $ProductVersion
    }
    if (-not [string]::IsNullOrWhiteSpace($Reference)) {
        $webHost.Reference = $Reference
    }
    if ($webHost.PSObject.Properties.Name -contains 'DocumentationRepository') {
        $webHost.DocumentationRepository = Get-Alm4DataverseDocumentationRepository
    }
    Publish-SetupWebState -Force
}

function Publish-SetupWebRepository {
    <#
    .SYNOPSIS
        Publishes the application repository shown in the browser header.
    .DESCRIPTION
        Called once the provider and repository are resolved. Repeated calls replace
        the header value, which lets setup show a newly created repository without a
        page reload.
    .PARAMETER Name
        Display name, for example project/repository or owner/repository.
    .PARAMETER Url
        Optional repository web URL.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter()][string]$Url
    )

    $webHost = Get-SetupWebHost
    if ($null -eq $webHost -or [string]::IsNullOrWhiteSpace($Name)) {
        return
    }

    $webHost.Repository = $Name
    $webHost.RepositoryUrl = $Url
    Publish-SetupWebState -Force
}

function Add-SetupWebActivity {
    <#
    .SYNOPSIS
        Appends one timestamped line to the browser activity drawer.
    .DESCRIPTION
        Entries are capped so a long session cannot grow the state payload without
        bound. Publishing is throttled; prompt and section changes force a flush.
    .PARAMETER Text
        Plain text to display. Secrets and entered values must never be logged here.
    .PARAMETER Tone
        Visual tone for the drawer.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string]$Text,
        [Parameter()][ValidateSet('info', 'success', 'warn', 'error', 'muted')][string]$Tone = 'info'
    )

    if ($null -eq (Get-SetupWebHost) -or [string]::IsNullOrWhiteSpace($Text)) {
        return
    }

    $script:SetupWebActivity.Add([pscustomobject]@{
            time = (Get-Date).ToString('HH:mm:ss')
            text = $Text
            tone = $Tone
        })
    while ($script:SetupWebActivity.Count -gt 400) {
        $script:SetupWebActivity.RemoveAt(0)
    }

    Publish-SetupWebState
}

function Get-SetupWebStatePayload {
    <#
    .SYNOPSIS
        Builds the JSON-ready state snapshot served to the browser.
    .OUTPUTS
        System.Collections.Specialized.OrderedDictionary
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param()

    $webHost = Get-SetupWebHost
    $activity = Get-Variable -Name 'SetupWebActivity' -Scope Script -ValueOnly -ErrorAction SilentlyContinue
    $activityItems = @()
    if ($null -ne $activity) {
        $activityItems = $activity.ToArray()
    }
    return [ordered]@{
        app      = if ($null -ne $webHost) { [string]$webHost.Provider } else { '' }
        title    = if ($null -ne $webHost) { [string]$webHost.Title } else { 'ALM4Dataverse setup' }
        version  = if ($null -ne $webHost) { [string]$webHost.Version } else { 'Development' }
        ref      = if ($null -ne $webHost) { [string]$webHost.Reference } else { '' }
        documentationRepository = if ($null -ne $webHost -and $webHost.PSObject.Properties.Name -contains 'DocumentationRepository') { [string]$webHost.DocumentationRepository } else { '' }
        repository = if ($null -ne $webHost) { [string]$webHost.Repository } else { '' }
        repositoryUrl = if ($null -ne $webHost) { [string]$webHost.RepositoryUrl } else { '' }
        section  = [string](Get-Variable -Name 'SetupWebSection' -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
        interactiveVersion = [long](Get-Variable -Name 'SetupWebInteractiveVersion' -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
        busy     = (Get-Variable -Name 'SetupWebBusy' -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
        prompt   = (Get-Variable -Name 'SetupWebPrompt' -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
        wizard   = (Get-Variable -Name 'SetupWebWizard' -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
        activity = $activityItems
        finished = [bool](Get-Variable -Name 'SetupWebFinished' -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
        copilot  = (Get-SetupCopilotUiState)
        assistant = (Get-SetupCopilotAssistantBridgeState)
    }
}

function Publish-SetupWebState {
    <#
    .SYNOPSIS
        Serializes the current browser state to the loopback host.
    .DESCRIPTION
        Normal activity writes are throttled to keep rapid console output cheap;
        Force publishes prompt changes and completion immediately.
    .PARAMETER Force
        Publishes regardless of the activity throttle.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][switch]$Force
    )

    $webHost = Get-SetupWebHost
    if ($null -eq $webHost) {
        return
    }

    $now = [datetime]::UtcNow
    $lastPublish = Get-Variable -Name 'SetupWebLastPublish' -Scope Script -ValueOnly -ErrorAction SilentlyContinue
    if (-not $Force -and $null -ne $lastPublish -and ($now - $lastPublish).TotalMilliseconds -lt 350) {
        return
    }

    $script:SetupWebLastPublish = $now
    $payload = Get-SetupWebStatePayload
    $json = ConvertTo-Json -InputObject $payload -Depth 32 -Compress
    $webHost.Server.SetState($json)
    Write-SetupLauncherHandshake -Force:$Force
}

function Publish-SetupWebBusy {
    <#
    .SYNOPSIS
        Replaces the current prompt with a working state and message.
    .PARAMETER Message
        Short description of the operation in progress.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Message
    )

    if ($null -eq (Get-SetupWebHost)) {
        return
    }

    $script:SetupWebPrompt = $null
    $script:SetupWebBusy = $Message
    if (Get-Command Clear-SetupCopilotPromptChoiceState -ErrorAction SilentlyContinue) { Clear-SetupCopilotPromptChoiceState }
    Publish-SetupWebState -Force
}

function Publish-SetupWebDeviceCode {
    <#
    .SYNOPSIS
        Publishes sign-in instructions in the browser header without changing the prompt.
    .DESCRIPTION
        Native sign-in tools print a one-time code and verification URL while they wait
        for the browser. The message is stored beside the state snapshot so polling can
        show it without republishing or re-rendering the setup screen. An empty value
        hides the banner.
    .PARAMETER Message
        Device-code instructions to display, or an empty string to hide the banner.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][AllowEmptyString()][string]$Message
    )

    $webHost = Get-SetupWebHost
    if ($null -eq $webHost) {
        return
    }

    $webHost.Server.PublishDeviceCode($Message)
}

function Read-SetupWebAction {
    <#
    .SYNOPSIS
        Waits for one browser action or returns null when the host stops.
    .PARAMETER TimeoutSeconds
        Negative waits indefinitely; zero checks once; positive waits that long.
    .OUTPUTS
        PSCustomObject from the posted JSON, or null on timeout/stop.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][int]$TimeoutSeconds = -1
    )

    $webHost = Get-SetupWebHost
    if ($null -eq $webHost) {
        throw 'Browser setup is not active.'
    }

    $timeoutMilliseconds = if ($TimeoutSeconds -lt 0) { -1 } else { $TimeoutSeconds * 1000 }
    $expiresAt = if ($TimeoutSeconds -gt 0) { [DateTime]::UtcNow.AddSeconds($TimeoutSeconds) } else { [DateTime]::MaxValue }
    while ($true) {
        $remaining = $timeoutMilliseconds
        if ($TimeoutSeconds -gt 0) {
            $remaining = [Math]::Max(0, [int][Math]::Ceiling(($expiresAt - [DateTime]::UtcNow).TotalMilliseconds))
        }
        $waitMilliseconds = $remaining
        if ($script:SetupCopilotDeviceFlowPending) {
            $waitMilliseconds = if ($remaining -lt 0) { 250 } else { [Math]::Min($remaining, 250) }
        }
        $rawAction = $webHost.Server.WaitForAction($waitMilliseconds)
        if ([string]::IsNullOrWhiteSpace($rawAction)) {
            $serverRunning = Get-OptionalObjectPropertyValue -InputObject $webHost.Server -PropertyName 'IsRunning'
            if ($null -ne $serverRunning -and -not [bool]$serverRunning) {
                return $null
            }
            if ($script:SetupCopilotDeviceFlowPending) {
                Update-SetupCopilotDeviceFlow
                if ($TimeoutSeconds -eq 0 -or [DateTime]::UtcNow -ge $expiresAt) {
                    return $null
                }
                continue
            }
            return $null
        }

        try {
            $action = $rawAction | ConvertFrom-Json
        }
        catch {
            throw "Could not read the browser setup action. $($_.Exception.Message)"
        }

        $actionName = [string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'action')
        $operation = [string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'operation')
        if ($actionName -eq 'copilot' -and $operation -ne 'execute') {
            try {
                Invoke-SetupCopilotUiAction -Action $action
            }
            catch {
                Set-SetupCopilotUiState -Status 'error' -Notice $_.Exception.Message
                Publish-SetupWebState -Force
            }
            if ($TimeoutSeconds -eq 0 -or [DateTime]::UtcNow -ge $expiresAt) {
                return $null
            }
            continue
        }

        return $action
    }
}

function Read-SetupWebPromptAction {
    <#
    .SYNOPSIS
        Reads an action whose id matches the active prompt.
    .DESCRIPTION
        Stale actions from an earlier prompt are discarded. An approved assistant plan
        for the active prompt is validated and converted to the normal prompt action
        here before the prompt reader processes it. A null result means the host
        stopped, so setup is cancelled rather than left waiting forever.
    .PARAMETER PromptId
        Active prompt identifier.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$PromptId,
        [Parameter()][int]$TimeoutSeconds = -1
    )

    while ($true) {
        $action = Read-SetupWebAction -TimeoutSeconds $TimeoutSeconds
        if ($null -eq $action) {
            throw ([System.OperationCanceledException]::new('The setup window stopped before a response was received.'))
        }

        $actionName = [string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'action')
        $operation = [string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'operation')
        if ($actionName -eq 'copilot' -and $operation -eq 'execute' -and $null -ne $script:SetupCopilotActivePromptChoiceState) {
            $capturedChoice = [pscustomobject]@{ Payload = $null }
            try {
                $completedChoiceSteps = @(Invoke-SetupCopilotApprovedPlan `
                        -Plan $action `
                        -Actions @() `
                        -ExecuteAction {
                            param($payload)
                            if ($null -ne $capturedChoice.Payload) {
                                throw 'A setup screen can accept one assistant choice at a time.'
                            }
                            $capturedChoice.Payload = $payload
                        } `
                        -ExecutedPlanTokens $script:SetupCopilotPromptPlanTokens)
                $completedTitles = @($completedChoiceSteps | ForEach-Object { [string]$_.Title }) -join '; '
                $agentActive = [bool]$script:SetupCopilotUiState.agentActive
                if ($agentActive) {
                    Add-SetupCopilotMessage -Role 'assistant' -Text ('Agent action: ' + $completedTitles + '.') -Kind 'action'
                }
                else {
                    Add-SetupCopilotMessage -Role 'assistant' -Text ('Completed the approved plan: ' + $completedTitles + '.') -Kind 'action'
                }
                Set-SetupCopilotUiState -Status (Get-SetupCopilotIdleStatus) -ClearPlan -Notice '' -LastPlan ([ordered]@{
                        id      = [string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'planToken')
                        status  = 'completed'
                        message = $completedTitles
                    })
                if ($agentActive) {
                    Set-SetupCopilotAgentContinuationReady
                }
            }
            catch {
                $choiceMessage = $_.Exception.Message
                Add-SetupCopilotMessage -Role 'assistant' -Text ('The plan stopped. ' + $choiceMessage) -Kind 'error'
                Stop-SetupCopilotAgentRun
                Set-SetupCopilotUiState -Status (Get-SetupCopilotIdleStatus) -ClearPlan -Notice '' -LastPlan ([ordered]@{
                        id      = [string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'planToken')
                        status  = 'failed'
                        message = $choiceMessage
                    })
                Publish-SetupWebState -Force
                continue
            }
            Publish-SetupWebState -Force
            if ($null -ne $capturedChoice.Payload) {
                return $capturedChoice.Payload
            }
            continue
        }

        $actionId = [string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'id')
        if (-not [string]::IsNullOrWhiteSpace($actionId) -and $actionId -ne $PromptId) {
            continue
        }

        $choiceState = $script:SetupCopilotActivePromptChoiceState
        if ($actionName -ne 'copilot' -and $null -ne $choiceState -and [bool]$choiceState.OperatorOnly) {
            $confirmationAnswer = switch ($actionName) {
                'yes' { 'Yes' }
                'no' { 'No' }
                'back' { 'Back' }
                'cancel' { 'Cancelled' }
                default { '' }
            }
            if (-not [string]::IsNullOrWhiteSpace($confirmationAnswer)) {
                Add-SetupCopilotOperatorConfirmationResult -PromptId $PromptId -Response $confirmationAnswer
            }
        }
        $protectedChoice = ($null -ne $choiceState -and ([bool]$choiceState.OperatorOnly -or [string]$choiceState.Kind -eq 'secret'))
        if ($actionName -in @('back', 'cancel') -and $protectedChoice) {
            $uiState = Get-SetupCopilotUiState
            if ([bool]$uiState.agentActive) {
                $answerLabel = if ($actionName -eq 'back') { 'Back' } else { 'Cancelled' }
                Stop-SetupCopilotAgentRun -Message "Agent stopped because the operator answered $answerLabel on the protected setup prompt."
                Set-SetupCopilotUiState -Status (Get-SetupCopilotIdleStatus) -ClearPlan -Notice ''
                Publish-SetupWebState -Force
            }
        }
        elseif ($actionName -ne 'copilot' -and $actionName -notin @('back', 'cancel') -and $protectedChoice) {
            $uiState = Get-SetupCopilotUiState
            if ([bool]$uiState.agentActive) {
                $script:SetupCopilotAgentResumeAfterPrompt = $true
            }
        }
        return $action
    }
}

function Invoke-SetupWebBackNavigation {
    # Mirrors Escape handling: steps return to the wizard, a root prompt cancels.
    [CmdletBinding()]
    param()

    $wizardContext = Get-SetupWizardContext
    if ($wizardContext -and -not $wizardContext.IsNavigationMenu) {
        Request-SetupWizardBack
    }

    throw ([System.OperationCanceledException]::new('Setup cancelled by user.'))
}

function Invoke-SetupWebCancelNavigation {
    # Mirrors cancelling the root prompt; the setup entrypoint reports the stop.
    [CmdletBinding()]
    param()

    throw ([System.OperationCanceledException]::new('Setup cancelled by user.'))
}

function Get-SetupWebPromptNavigation {
    <#
    .SYNOPSIS
        Resolves back versus cancel controls for the active wizard context.
    .OUTPUTS
        PSCustomObject with AllowBack and CancelLabel.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    $wizardContext = Get-SetupWizardContext
    $allowBack = [bool]($wizardContext -and -not $wizardContext.IsNavigationMenu)
    return [pscustomobject]@{
        AllowBack  = $allowBack
        CancelLabel = if ($allowBack) { $null } else { 'Cancel setup' }
    }
}

function Get-SetupWebPromptBase {
    <#
    .SYNOPSIS
        Builds the shared prompt envelope consumed by the browser UI.
    .DESCRIPTION
        Consumes pending guidance and content blocks unless explicit values are
        supplied. The returned ordered dictionary excludes any secret value.
    .PARAMETER Kind
        Browser prompt renderer kind.
    .PARAMETER Title
        Main prompt heading.
    .PARAMETER Eyebrow
        Overline text; defaults to the current setup section.
    .PARAMETER Blocks
        Optional pre-built content blocks; defaults to the pending block list.
    .OUTPUTS
        System.Collections.Specialized.OrderedDictionary
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)][string]$Kind,
        [Parameter(Mandatory)][string]$Title,
        [Parameter()][string]$Eyebrow,
        [Parameter()][object[]]$Blocks,
        [Parameter()][switch]$AllowBack,
        [Parameter()][string]$CancelLabel
    )

    $guidance = Get-SetupWebPendingGuidance
    $effectiveBlocks = if ($PSBoundParameters.ContainsKey('Blocks')) { @($Blocks) } else { @(Get-SetupWebContentQueue) }
    $effectiveEyebrow = if ([string]::IsNullOrWhiteSpace($Eyebrow)) {
        $currentSection = Get-SetupCurrentSectionMessage
        if ([string]::IsNullOrWhiteSpace([string]$currentSection)) { 'Setup' } else { [string]$currentSection }
    }
    else {
        $Eyebrow
    }

    return [ordered]@{
        id          = [guid]::NewGuid().ToString('N')
        kind        = $Kind
        title       = $Title
        eyebrow     = $effectiveEyebrow
        guidance    = @($(if ($null -ne $guidance) { $guidance.Lines } else { @() }) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        helpUrl     = [string]$(if ($null -ne $guidance) { $guidance.HelpUrl } else { '' })
        allowBack   = [bool]$AllowBack
        cancelLabel = $CancelLabel
        error       = $null
        blocks      = @($effectiveBlocks)
    }
}

function Publish-SetupWebPrompt {
    <#
    .SYNOPSIS
        Publishes one prompt and returns its identifier.
    .PARAMETER Prompt
        Ordered dictionary built by the web prompt readers.
    .OUTPUTS
        System.String prompt identifier.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Prompt
    )

    $script:SetupWebPrompt = $Prompt
    $script:SetupWebBusy = $null
    $script:SetupWebFinished = $false
    if ([string](Get-OptionalObjectPropertyValue -InputObject $Prompt -PropertyName 'kind') -ne 'dashboard') {
        Set-SetupCopilotPromptContext -Prompt $Prompt
    }
    $script:SetupWebInteractiveVersion = [long]$script:SetupWebInteractiveVersion + 1
    Publish-SetupWebState -Force
    return [string]$Prompt['id']
}

function Invoke-SetupDashboardWeb {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][scriptblock]$Refresh,
        [Parameter(Mandatory)][string]$Title,
        [Parameter()][scriptblock]$ActionHandler
    )

    $actionError = $null
    $copilotActions = @()
    $copilotSessionKey = [guid]::NewGuid().ToString('n')
    $executedCopilotPlanTokens = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    while ($true) {
        $snapshot = & $Refresh
        if ($null -eq $snapshot) {
            throw "Could not load the $Title dashboard."
        }

        $prompt = Get-SetupWebPromptBase -Kind 'dashboard' -Title $Title -Eyebrow 'Project dashboard' -Blocks @()
        $prompt['snapshot'] = $snapshot
        $prompt['error'] = $actionError
        $prompt['actions'] = @(
            [ordered]@{ id = 'refresh'; label = 'Refresh dashboard'; kind = 'secondary'; enabled = $true }
            [ordered]@{ id = 'return'; label = 'Return to setup'; kind = 'ghost'; enabled = $true }
        )
        $promptId = Publish-SetupWebPrompt -Prompt $prompt
        $copilotActions = @(New-SetupCopilotDashboardAction -Snapshot $snapshot -SessionKey $copilotSessionKey)
        $dashboardGuidance = @(Get-OptionalObjectPropertyValue -InputObject $prompt -PropertyName 'guidance' | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) } | ForEach-Object { [string]$_ })
        $dashboardHelpUrl = [string](Get-OptionalObjectPropertyValue -InputObject $prompt -PropertyName 'helpUrl')
        $dashboardHelpHint = if (-not [string]::IsNullOrWhiteSpace($dashboardHelpUrl)) { 'Offer this setup guide link (the same page F1 opens in setup) when the user needs more help: ' + $dashboardHelpUrl } else { '' }
        Set-SetupCopilotContext -Surface 'Project dashboard' -Context ([ordered]@{
                dashboard = $snapshot
                guidance  = @($dashboardGuidance)
                helpUrl   = $dashboardHelpUrl
                helpHint  = $dashboardHelpHint
                error     = $actionError
            }) -Actions $copilotActions
        Publish-SetupWebState -Force
        $action = Read-SetupWebPromptAction -PromptId $promptId
        if ($null -eq $action -or [string]$action.operation -eq 'return') {
            return
        }
        $actionAction = [string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'action')
        $actionOperation = [string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'operation')
        if ($actionAction -eq 'copilot' -and $actionOperation -eq 'execute') {
            try {
                Set-SetupCopilotUiState -Status 'busy' -Notice 'Running the approved plan…'
                Publish-SetupWebState -Force
                $completedSteps = @(Invoke-SetupCopilotApprovedPlan `
                        -Plan $action `
                        -Actions $copilotActions `
                        -ExecuteAction $ActionHandler `
                        -ExecutedPlanTokens $executedCopilotPlanTokens)
                $titles = @($completedSteps | ForEach-Object { [string]$_.Title }) -join '; '
                $agentActive = [bool]$script:SetupCopilotUiState.agentActive
                if ($agentActive) {
                    Add-SetupCopilotMessage -Role 'assistant' -Text ("Agent action: " + $titles + ". No other action was started.") -Kind 'action'
                }
                else {
                    Add-SetupCopilotMessage -Role 'assistant' -Text ("Completed the approved plan: " + $titles + ". No other action was started.") -Kind 'action'
                }
                Set-SetupCopilotUiState -Status (Get-SetupCopilotIdleStatus) -ClearPlan -Notice '' -LastPlan ([ordered]@{ id = [string]$action.planToken; status = 'completed'; message = $titles })
                if ($agentActive) {
                    Set-SetupCopilotAgentContinuationReady
                }
                $actionError = $null
            }
            catch {
                if ($_.Exception -is [System.OperationCanceledException] -or (Test-IsUserInterruptException -Exception $_.Exception)) {
                    throw
                }
                $message = $_.Exception.Message
                Add-SetupCopilotMessage -Role 'assistant' -Text ("The plan stopped. " + $message) -Kind 'error'
                Stop-SetupCopilotAgentRun
                Set-SetupCopilotUiState -Status (Get-SetupCopilotIdleStatus) -ClearPlan -Notice '' -LastPlan ([ordered]@{ id = [string]$action.planToken; status = 'failed'; message = $message })
                $actionError = $message
            }
            Publish-SetupWebState -Force
            continue
        }
        if ($actionOperation -eq 'refresh') {
            $actionError = $null
            continue
        }
        if ($null -ne $ActionHandler -and $actionOperation -ne 'refresh') {
            try {
                & $ActionHandler $action
                $actionError = $null
            }
            catch {
                if ($_.Exception -is [System.OperationCanceledException] -or (Test-IsUserInterruptException -Exception $_.Exception)) {
                    throw
                }
                $actionError = $_.Exception.Message
            }
        }
    }
}

function Get-SetupWebPendingGuidance {
    # Returns the guidance stored by the last prompt frame, or null.
    [CmdletBinding()]
    param()

    return (Get-Variable -Name 'SetupWebPendingGuidance' -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
}

function Get-SetupWebContentQueue {
    # Returns and clears content blocks queued by the previous summary helpers.
    [CmdletBinding()]
    [OutputType([object[]])]
    param()

    $blocks = (Get-Variable -Name 'SetupWebPendingBlocks' -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
    $script:SetupWebPendingBlocks = @()
    return @($blocks)
}

function Add-SetupWebContentBlock {
    <#
    .SYNOPSIS
        Queues display content for the next browser prompt or review capture.
    .PARAMETER Block
        JSON-ready display block.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Block
    )

    $capture = Get-Variable -Name 'SetupWebCaptureBlocks' -Scope Script -ValueOnly -ErrorAction SilentlyContinue
    if ($null -ne $capture) {
        $capture.Add($Block)
        return
    }

    $script:SetupWebPendingBlocks = @(Get-SetupWebContentQueue) + @($Block)
}

function Enable-SetupWebOverride {
    <#
    .SYNOPSIS
        Replaces console presentation and prompt commands with browser versions.
    .DESCRIPTION
        Only the setup script's function scope is changed, so the process host and
        unrelated scripts keep their normal Write-Host and prompt behavior. The
        original helpers remain available under their setup names for reuse.
    #>
    [CmdletBinding()]
    param()

    $overrides = [ordered]@{
        'Select-FromMenu'                 = 'Read-SetupWebMenu'
        'Select-MultipleFromMenu'         = 'Read-SetupWebMultipleSelection'
        'Read-YesNo'                      = 'Read-SetupWebYesNo'
        'Read-SetupApplyConfirmation'     = 'Read-SetupWebApplyConfirmation'
        'Read-TextWithDefault'            = 'Read-SetupWebTextWithDefault'
        'Read-MultilineText'              = 'Read-SetupWebMultilineText'
        'Read-SecretText'                 = 'Read-SetupWebSecretText'
        'Write-Section'                   = 'Write-SetupWebSection'
        'Write-SetupDashboard'            = 'Write-SetupWebDashboard'
        'Write-SetupPromptFrame'          = 'Write-SetupWebPromptFrame'
        'Write-SetupGuidance'             = 'Write-SetupWebGuidance'
        'Show-SetupPromptGuidance'        = 'Show-SetupWebPromptGuidance'
        'Show-SetupStatusBarAtBottom'     = 'Show-SetupWebStatusBar'
        'Clear-SetupStatusBarAtBottom'    = 'Clear-SetupWebStatusBar'
        'Invoke-SetupWizard'              = 'Invoke-SetupWebWizard'
        'Write-SetupWizardApplyFailure'   = 'Write-SetupWebWizardApplyFailure'
        'Show-SetupChangeReview'          = 'Show-SetupWebChangeReview'
        'Show-SetupSideBySideDiff'        = 'Show-SetupWebSideBySideDiff'
        'Show-SetupFileChangeSummary'     = 'Show-SetupWebFileChangeSummary'
        'Show-SetupResourceChangeSummary' = 'Show-SetupWebResourceChangeSummary'
        'Show-SetupCompletionScreen'      = 'Show-SetupWebCompletionScreen'
        'Invoke-WithSpectreStatus'        = 'Invoke-SetupWebStatus'
        'Invoke-WithErrorHandling'        = 'Invoke-SetupWebErrorHandling'
        'Show-SetupActivityOutputPanel'   = 'Show-SetupWebActivityOutputPanel'
        'Wait-ForUserAcknowledgement'     = 'Wait-SetupWebAcknowledgement'
        'Show-KeyValueSummaryTable'       = 'Show-SetupWebKeyValueSummaryTable'
        'Show-BranchEnvironmentMappingTable' = 'Show-SetupWebBranchEnvironmentMappingTable'
        'Show-SetupDataEntriesTable'      = 'Show-SetupWebDataEntriesTable'
        'Show-EnvironmentConfigurationTable' = 'Show-SetupWebEnvironmentConfigurationTable'
        'Show-SpectreMetricCard'          = 'Show-SetupWebMetricCard'
        'Show-SetupFilePreview'           = 'Show-SetupWebFilePreview'
        'Invoke-SetupDeviceCodeAuthentication' = 'Read-SetupWebDeviceCodeAuthentication'
        'Write-Host'                      = 'Write-SetupWebHost'
    }

    foreach ($targetName in $overrides.Keys) {
        $sourceName = $overrides[$targetName]
        $sourceCommand = Get-Command -Name $sourceName -CommandType Function -ErrorAction Stop
        Set-Item -Path "Function:script:$targetName" -Value $sourceCommand.ScriptBlock
    }
}

function Complete-SetupWebPrompt {
    # Clears the answered prompt so the browser immediately shows work in progress.
    [CmdletBinding()]
    param(
        [Parameter()][string]$Message = 'Continuing...'
    )

    if ($null -eq (Get-SetupWebHost)) {
        return
    }

    $script:SetupWebPrompt = $null
    $script:SetupWebBusy = $Message
    if (Get-Command Clear-SetupCopilotPromptChoiceState -ErrorAction SilentlyContinue) { Clear-SetupCopilotPromptChoiceState }
    if (Get-Command Resume-SetupCopilotAgentAfterOperator -ErrorAction SilentlyContinue) { Resume-SetupCopilotAgentAfterOperator }
    Publish-SetupWebState -Force
}

function Write-SetupWebSection {
    # Web equivalent of Write-Section: resets the prompt and publishes the section.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Message,
        [Parameter()][string[]]$GuidanceLines,
        [Parameter()][string]$GuidanceDocRelativePath,
        [Parameter()][string]$GuidanceRef
    )

    $script:SetupCurrentSectionMessage = $Message
    Clear-SetupPromptDocContext
    $script:SetupGuidancePanelVisible = $false
    $script:SetupWebSection = $Message
    $script:SetupWebPrompt = $null
    $script:SetupWebPendingBlocks = @()
    $script:SetupWebPendingGuidance = $null
    $script:SetupWebBusy = "Working on $Message..."
    if (Get-Command Clear-SetupCopilotPromptChoiceState -ErrorAction SilentlyContinue) { Clear-SetupCopilotPromptChoiceState }
    Add-SetupWebActivity -Text $Message -Tone 'info'

    if (($GuidanceLines -and @($GuidanceLines).Count -gt 0) -or -not [string]::IsNullOrWhiteSpace($GuidanceDocRelativePath)) {
        Write-SetupWebGuidance `
            -Lines @($GuidanceLines) `
            -DocRelativePath $GuidanceDocRelativePath `
            -Ref $GuidanceRef `
            -Header "$Message guidance"
    }

    Publish-SetupWebState -Force
}

function Write-SetupWebDashboard {
    # The browser shell always shows the logo, so only the section heading changes.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'IncludeTrailingSpacer', Justification = 'Compatibility parameter retained; browser layout owns vertical spacing.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'ShowProductBrand', Justification = 'The browser shell always displays the product mark.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Message,
        [Parameter()][switch]$IncludeTrailingSpacer,
        [Parameter()][switch]$ShowProductBrand
    )

    if (-not [string]::IsNullOrWhiteSpace($Message)) {
        $script:SetupWebSection = $Message
    }
}

function Write-SetupWebGuidance {
    <#
    .SYNOPSIS
        Stores guidance for the next browser prompt instead of drawing a console panel.
    .DESCRIPTION
        Preserves the prompt-document context and help URL behavior of Write-SetupGuidance.
        Blank lines are omitted; no content and no documentation page renders nothing.
    .PARAMETER Header
        Guidance heading or prompt title.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'OmitTrailingSpacer', Justification = 'Compatibility parameter retained; browser layout owns spacing.')]
    [CmdletBinding()]
    param(
        [Parameter()][string[]]$Lines,
        [Parameter()][string]$DocRelativePath,
        [Parameter()][string]$Ref,
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Header,
        [Parameter()][switch]$SkipContextUpdate,
        [Parameter()][switch]$OmitTrailingSpacer
    )

    if (-not $SkipContextUpdate) {
        Set-SetupPromptDocContext -DocRelativePath $DocRelativePath -Ref $Ref
    }

    $contentLines = @($Lines | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    $docUrl = Get-SetupPromptHelpUrl -DocRelativePath $DocRelativePath -Ref $Ref
    if ([string]::IsNullOrWhiteSpace($docUrl)) {
        Remove-Variable -Name 'SetupActivePromptHelpUrl' -Scope Script -ErrorAction SilentlyContinue
    }
    else {
        $script:SetupActivePromptHelpUrl = $docUrl
    }

    if ($contentLines.Count -eq 0 -and [string]::IsNullOrWhiteSpace($docUrl)) {
        return
    }

    $effectiveHeader = $Header.Trim()
    if ([string]::IsNullOrWhiteSpace($effectiveHeader)) {
        throw 'Write-SetupGuidance requires a specific non-empty header.'
    }

    $script:SetupWebPendingGuidance = [pscustomobject]@{
        Header  = $effectiveHeader
        Lines   = $contentLines
        HelpUrl = $docUrl
    }
    $script:SetupGuidancePanelVisible = $true
}

function Show-SetupWebPromptGuidance {
    # Stores prompt-local guidance without replacing the section documentation context.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'OmitTrailingSpacer', Justification = 'Compatibility parameter retained; browser layout owns spacing.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$PromptText,
        [Parameter()][string[]]$GuidanceLines,
        [Parameter()][string]$DocRelativePath,
        [Parameter()][string]$Ref,
        [Parameter()][switch]$OmitTrailingSpacer
    )

    $effectiveLines = @($GuidanceLines | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    $docUrl = Get-SetupPromptHelpUrl -DocRelativePath $DocRelativePath -Ref $Ref
    if ([string]::IsNullOrWhiteSpace($docUrl) -and $effectiveLines.Count -eq 0) {
        return
    }

    if ([string]::IsNullOrWhiteSpace($docUrl)) {
        Remove-Variable -Name 'SetupActivePromptHelpUrl' -Scope Script -ErrorAction SilentlyContinue
    }
    else {
        $script:SetupActivePromptHelpUrl = $docUrl
    }

    $script:SetupWebPendingGuidance = [pscustomobject]@{
        Header  = $(if ([string]::IsNullOrWhiteSpace($PromptText)) { 'Prompt guidance' } else { $PromptText })
        Lines   = $effectiveLines
        HelpUrl = $docUrl
    }
    $script:SetupGuidancePanelVisible = $true
}

function Write-SetupWebPromptFrame {
    <#
    .SYNOPSIS
        Prepares section, guidance and help metadata for one browser prompt.
    .DESCRIPTION
        Mirrors Write-SetupPromptFrame defaults. PreserveExistingContent keeps the
        current guidance, and SkipPromptGuidance suppresses prompt-specific lines.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'ShowProductBrand', Justification = 'The browser shell always displays the product mark.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$PromptText,
        [Parameter(Mandatory)][ValidateSet('Menu', 'Text', 'YesNo', 'Secret', 'Multiline', 'MultiSelect')][string]$PromptKind,
        [Parameter()][string[]]$PromptGuidanceLines,
        [Parameter()][string]$PromptGuidanceDocRelativePath,
        [Parameter()][string]$PromptGuidanceRef,
        [Parameter()][switch]$ShowProductBrand,
        [Parameter()][switch]$PreserveExistingContent,
        [Parameter()][switch]$SkipPromptGuidance
    )

    $currentSectionMessage = Get-SetupCurrentSectionMessage
    if (-not $PreserveExistingContent) {
        $script:SetupWebSection = if ([string]::IsNullOrWhiteSpace([string]$currentSectionMessage)) { $PromptText } else { [string]$currentSectionMessage }
    }

    $guidancePanelVisible = [bool](Get-Variable -Name 'SetupGuidancePanelVisible' -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
    if ($PreserveExistingContent -and $guidancePanelVisible) {
        return
    }

    $helpUrl = Get-SetupPromptHelpUrl -DocRelativePath $PromptGuidanceDocRelativePath -Ref $PromptGuidanceRef
    if ([string]::IsNullOrWhiteSpace($helpUrl)) {
        Remove-Variable -Name 'SetupActivePromptHelpUrl' -Scope Script -ErrorAction SilentlyContinue
    }
    else {
        $script:SetupActivePromptHelpUrl = $helpUrl
    }

    $effectiveGuidanceLines = if ($SkipPromptGuidance) {
        @()
    }
    else {
        @($PromptGuidanceLines | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    }
    $effectiveGuidanceLines = @($effectiveGuidanceLines)

    if ($effectiveGuidanceLines.Count -eq 0) {
        $effectiveGuidanceLines = switch ($PromptKind) {
            'Menu' { @('Choose the option that fits your setup.', 'You can return to earlier setup steps at any time.') }
            'Text' { @('Enter the requested value. When a default is available, the field is pre-filled and Reset to default restores it.') }
            'Multiline' { @('Paste or type the complete value. Multi-line content is supported.') }
            'YesNo' { @('Choose Yes or No. The highlighted choice is the default.') }
            'Secret' { @('Input is masked while typing and is never included in setup summaries.') }
        }
    }

    $script:SetupWebPendingGuidance = [pscustomobject]@{
        Header  = $PromptText
        Lines   = $effectiveGuidanceLines
        HelpUrl = $helpUrl
    }
    $script:SetupGuidancePanelVisible = $true
}

function Read-SetupWebMenu {
    <#
    .SYNOPSIS
        Browser replacement for Select-FromMenu.
    .DESCRIPTION
        Renders choices as cards with action and dim styling preserved. Even a single
        item stays a menu choice; callers that need a yes/no answer use Read-YesNo.
        Back unwinds to the wizard; Cancel stops a root prompt. Returns the zero-based
        item index, or null for no items.
    .PARAMETER Title
        Prompt heading.
    .PARAMETER Items
        Choice labels.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseOutputTypeCorrectly', '', Justification = 'The browser menu returns an item index or null; the analyzer infers the null path as a dictionary.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Title,
        [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$Items,
        [Parameter()][string[]]$PromptGuidanceLines,
        [Parameter()][string]$PromptGuidanceDocRelativePath,
        [Parameter()][string]$PromptGuidanceRef,
        [Parameter()][switch]$ShowProductBrand,
        [Parameter()][switch]$PreserveExistingContent,
        [Parameter()][switch]$SkipPromptGuidance,
        [Parameter()][string[]]$ActionItems = @(),
        [Parameter()][string]$ActionSectionTitle = '---',
        [Parameter()][switch]$ActionSectionFirst,
        [Parameter()][string[]]$DimItems = @(),
        [Parameter()][AllowEmptyCollection()][object[]]$MenuSections = @(),
        [Parameter()][System.Collections.IDictionary]$ItemStyles,
        [Parameter()][System.Collections.IDictionary]$ItemHelp
    )

    if ($Items.Count -eq 0) {
        return $null
    }
    $resolvedMenuSections = @(Resolve-SetupMenuSection -Items $Items -MenuSections $MenuSections)
    if ($resolvedMenuSections.Count -gt 0 -and ($ActionItems.Count -gt 0 -or $ActionSectionFirst)) {
        throw 'MenuSections cannot be combined with ActionItems or ActionSectionFirst.'
    }

    $null = $ItemStyles
    $navigation = Get-SetupWebPromptNavigation
    Write-SetupWebPromptFrame `
        -PromptText $Title `
        -PromptKind 'Menu' `
        -PromptGuidanceLines $PromptGuidanceLines `
        -PromptGuidanceDocRelativePath $PromptGuidanceDocRelativePath `
        -PromptGuidanceRef $PromptGuidanceRef `
        -ShowProductBrand:$ShowProductBrand `
        -PreserveExistingContent:$PreserveExistingContent `
        -SkipPromptGuidance:$SkipPromptGuidance

    $sectionActionByIndex = [bool[]]::new($Items.Count)
    $tableCellsByIndex = @{}
    $tableActionsByIndex = @{}
    $treeRowsByIndex = @{}
    $rowCanEditByIndex = @{}
    if ($resolvedMenuSections.Count -gt 0) {
        foreach ($section in $resolvedMenuSections) {
            if ($section.IsAction) {
                for ($sectionIndex = $section.StartIndex; $sectionIndex -lt ($section.StartIndex + $section.ItemCount); $sectionIndex++) {
                    $sectionActionByIndex[$sectionIndex] = $true
                }
            }
            if ($section.Layout -eq 'Tree') {
                for ($rowIndex = 0; $rowIndex -lt $section.ItemCount; $rowIndex++) {
                    $treeIndex = $section.StartIndex + $rowIndex
                    $treeRowsByIndex[$treeIndex] = $section.Rows[$rowIndex]
                    $tableActionsByIndex[$treeIndex] = @($section.Rows[$rowIndex].Actions)
                    $rowCanEditByIndex[$treeIndex] = [bool]$section.Rows[$rowIndex].CanEdit
                }
            }
            elseif (@($section.Columns).Count -gt 0) {
                for ($rowIndex = 0; $rowIndex -lt $section.ItemCount; $rowIndex++) {
                    $tableRowIndex = $section.StartIndex + $rowIndex
                    $tableCellsByIndex[$tableRowIndex] = @($section.Rows[$rowIndex].Cells)
                    $tableActionsByIndex[$tableRowIndex] = @($section.Rows[$rowIndex].Actions)
                    $rowCanEditByIndex[$tableRowIndex] = [bool]$section.Rows[$rowIndex].CanEdit
                }
            }
        }
    }
    $displayItems = @(
        for ($itemIndex = 0; $itemIndex -lt $Items.Count; $itemIndex++) {
            $item = $Items[$itemIndex]
            $isActionItem = if ($resolvedMenuSections.Count -gt 0) {
                $sectionActionByIndex[$itemIndex]
            }
            else {
                $ActionItems -contains $item
            }
            [ordered]@{
                label      = [string]$item
                action     = $isActionItem
                actionRole = if ($isActionItem) { Get-SetupMenuActionRole -Label $item } else { '' }
                dimmed     = ($DimItems -contains $item)
                hint       = if ($null -ne $ItemHelp -and $ItemHelp.Contains($item)) { [string]$ItemHelp[$item] } else { '' }
                depth      = if ($treeRowsByIndex.ContainsKey($itemIndex)) { [int]$treeRowsByIndex[$itemIndex].Depth } else { 0 }
                icon       = if ($treeRowsByIndex.ContainsKey($itemIndex)) { [string]$treeRowsByIndex[$itemIndex].Icon } else { '' }
                cells      = if ($tableCellsByIndex.ContainsKey($itemIndex)) { ,@($tableCellsByIndex[$itemIndex]) } else { ,@() }
                rowActions = if ($tableActionsByIndex.ContainsKey($itemIndex)) {
                    ,@($tableActionsByIndex[$itemIndex] | ForEach-Object {
                            [ordered]@{ name = $_.Name; disabled = [bool]$_.Disabled }
                        })
                }
                else { ,@() }
                editable   = if ($rowCanEditByIndex.ContainsKey($itemIndex)) {
                    [bool]$rowCanEditByIndex[$itemIndex]
                }
                else {
                    $true
                }
            }
        }
    )

    $prompt = Get-SetupWebPromptBase -Kind 'menu' -Title $Title -AllowBack:$navigation.AllowBack -CancelLabel $navigation.CancelLabel
    $prompt['items'] = @($displayItems)
    $prompt['actionFirst'] = [bool]$ActionSectionFirst
    $prompt['actionSectionTitle'] = $ActionSectionTitle
    if ($resolvedMenuSections.Count -gt 0) {
        $prompt['sections'] = @(
            foreach ($section in $resolvedMenuSections) {
                [ordered]@{
                    title      = $section.Title
                    startIndex = $section.StartIndex
                    itemCount  = $section.ItemCount
                    isAction   = $section.IsAction
                    layout     = $section.Layout.ToLowerInvariant()
                    columns    = @($section.Columns)
                }
            }
        )
    }
    $promptId = Publish-SetupWebPrompt -Prompt $prompt

    while ($true) {
        $action = Read-SetupWebPromptAction -PromptId $promptId
        switch ([string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'action')) {
            'choose' {
                $selectedIndex = -1
                $selectedValue = Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'value'
                if ($null -eq $selectedValue -or -not [int]::TryParse([string]$selectedValue, [ref]$selectedIndex) -or
                    $selectedIndex -lt 0 -or $selectedIndex -ge $Items.Count) {
                    return $null
                }

                $selectedLabel = [string]$Items[$selectedIndex]
                Add-SetupWebActivity -Text "Selected: $selectedLabel" -Tone 'muted'
                if ($selectedLabel -eq 'Back' -or $selectedLabel -like '< Back*') {
                    Invoke-SetupWebBackNavigation
                }

                Complete-SetupWebPrompt -Message "Opening $selectedLabel..."
                return $selectedIndex
            }
            'rowAction' {
                $rowIndex = -1
                $rowActionName = [string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'rowAction')
                $actionValue = Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'value'
                if ($null -eq $actionValue -or
                    -not [int]::TryParse([string]$actionValue, [ref]$rowIndex) -or
                    $rowIndex -lt 0 -or $rowIndex -ge $Items.Count -or
                    -not $tableActionsByIndex.ContainsKey($rowIndex)) {
                    return $null
                }
                $rowAction = @($tableActionsByIndex[$rowIndex] | Where-Object { $_.Name -ceq $rowActionName -and -not $_.Disabled } | Select-Object -First 1)
                if ($rowAction.Count -eq 0) {
                    return $null
                }

                $selectedLabel = [string]$Items[$rowIndex]
                Add-SetupWebActivity -Text "Selected $rowActionName for $selectedLabel" -Tone 'muted'
                Complete-SetupWebPrompt -Message "Opening $selectedLabel..."
                return [pscustomobject]@{
                    Kind   = 'RowAction'
                    Index  = $rowIndex
                    Action = $rowActionName
                }
            }
            'back' { Invoke-SetupWebBackNavigation }
            'cancel' { Invoke-SetupWebCancelNavigation }
        }
    }
}

function Read-SetupWebRepositoryPath {
    <#
    .SYNOPSIS
        Browser file picker used by component mapping and asset selection.
    .DESCRIPTION
        Publishes one visual browse prompt at a time with breadcrumbs, entries and
        per-entry markers. Folders open in place; files return when the caller allows
        them. Refresh rescans the working tree, remote refresh fast-forwards when the
        checkout is clean, and typed paths accept either a folder or a file. Back and
        Cancel follow the same wizard navigation contract as the menu prompts.
    .PARAMETER RepositoryRoot
        Working tree that setup may read.
    .PARAMETER InitialRelativePath
        Folder to open first, relative to the repository root.
    .PARAMETER Title
        Prompt heading.
    .PARAMETER AllowFiles
        Whether files can be selected in addition to folders.
    .PARAMETER UploadExtensions
        Optional extensions accepted by the browser's upload action, such as
        '.xml'. An empty list accepts any file extension.
    .PARAMETER RepositoryBranch
        Branch used by the remote refresh action.
    .OUTPUTS
        System.String repository-relative path, or null when the user cancels.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter()][AllowEmptyString()][string]$InitialRelativePath = '',
        [Parameter(Mandatory)][string]$Title,
        [Parameter()][switch]$AllowFiles,
        [Parameter()][string[]]$UploadExtensions = @(),
        [Parameter()][string]$RepositoryBranch = 'main',
        [Parameter()][string]$HelpDocRelativePath,
        [Parameter()][string]$HelpRef
    )

    $currentPath = Get-SetupComponentRelativePath -RepositoryRoot $RepositoryRoot -Path $InitialRelativePath
    $normalizedUploadExtensions = @($UploadExtensions | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object {
            $extension = $_.Trim().ToLowerInvariant()
            if (-not $extension.StartsWith('.')) { $extension = ".$extension" }
            $extension
        } | Select-Object -Unique)
    $navigation = Get-SetupWebPromptNavigation
    Write-SetupWebPromptFrame `
        -PromptText $Title `
        -PromptKind 'Menu' `
        -PromptGuidanceLines @(
            'Open folders to browse the repository without leaving setup.'
            'Markers identify projects, Code Apps and npm packages.'
            'Refresh rescans the working tree; remote refresh is fast-forward only.'
        ) `
        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
        -PromptGuidanceRef $HelpRef

    $errorMessage = $null
    while ($true) {
        $entries = @(Get-SetupRepositoryPathEntry -RepositoryRoot $RepositoryRoot -RelativePath $currentPath)
        $breadcrumbs = @(Get-SetupRepositoryBreadcrumb -RelativePath $currentPath | ForEach-Object {
                [ordered]@{ label = [string]$_.Label; path = [string]$_.Path }
            })
        $displayEntries = @(
            foreach ($entry in $entries) {
                if (-not $entry.IsDirectory -and -not $AllowFiles) { continue }
                [ordered]@{
                    name      = [string]$entry.Name
                    path      = [string]$entry.RelativePath
                    directory = [bool]$entry.IsDirectory
                    markers   = @($entry.Markers)
                }
            }
        )

        $promptState = Get-SetupWebPromptBase -Kind 'browse' -Title $Title -AllowBack:$navigation.AllowBack -CancelLabel $navigation.CancelLabel
        $promptState['path'] = $currentPath
        $promptState['breadcrumbs'] = @($breadcrumbs)
        $promptState['entries'] = @($displayEntries)
        $promptState['allowFiles'] = [bool]$AllowFiles
        $promptState['allowUpload'] = [bool]$AllowFiles
        if ($AllowFiles) {
            $promptState['uploadAccept'] = ($normalizedUploadExtensions -join ',')
            $promptState['uploadLabel'] = 'Upload file'
        }
        $promptState['repositoryBranch'] = [string]$RepositoryBranch
        $promptState['error'] = $errorMessage
        $promptStateId = Publish-SetupWebPrompt -Prompt $promptState
        $errorMessage = $null

        $navigationAction = $null
        while ($true) {
            $action = Read-SetupWebPromptAction -PromptId $promptStateId
            $actionName = [string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'action')
            $actionValue = [string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'value')

            switch ($actionName) {
                'enter' {
                    try {
                        $targetPath = Get-SetupComponentRelativePath -RepositoryRoot $RepositoryRoot -Path $actionValue
                        if (-not (Test-Path -LiteralPath (Join-Path $RepositoryRoot $targetPath) -PathType Container)) {
                            throw "Folder '$targetPath' does not exist."
                        }
                        $currentPath = $targetPath
                        $navigationAction = 'refresh'
                    }
                    catch {
                        $errorMessage = $_.Exception.Message
                        $navigationAction = 'refresh'
                    }
                }
                'select' {
                    try {
                        $targetPath = Get-SetupComponentRelativePath -RepositoryRoot $RepositoryRoot -Path $actionValue
                        $fullPath = Join-Path $RepositoryRoot $targetPath
                        if (-not (Test-Path -LiteralPath $fullPath)) {
                            throw "Path '$targetPath' does not exist."
                        }
                        if ((Test-Path -LiteralPath $fullPath -PathType Leaf) -and -not $AllowFiles) {
                            throw 'Select a folder, not a file, for this component.'
                        }
                        Complete-SetupWebPrompt -Message "Selected $targetPath."
                        return $targetPath
                    }
                    catch {
                        $errorMessage = $_.Exception.Message
                        $navigationAction = 'refresh'
                    }
                }
                'use-current' {
                    Complete-SetupWebPrompt -Message 'Folder selected.'
                    return $currentPath
                }
                'up' {
                    $parentPath = Split-Path -Path $currentPath -Parent
                    $currentPath = if ([string]::IsNullOrWhiteSpace($parentPath)) { '' } else { $parentPath.Replace('\', '/') }
                    $navigationAction = 'refresh'
                }
                'manual' {
                    try {
                        $targetPath = Get-SetupComponentRelativePath -RepositoryRoot $RepositoryRoot -Path $actionValue
                        $fullPath = Join-Path $RepositoryRoot $targetPath
                        if (-not (Test-Path -LiteralPath $fullPath)) {
                            throw "Path '$targetPath' does not exist in the repository."
                        }
                        if (Test-Path -LiteralPath $fullPath -PathType Leaf) {
                            if (-not $AllowFiles) {
                                throw 'Select a folder, not a file, for this component.'
                            }
                            Complete-SetupWebPrompt -Message "Selected $targetPath."
                            return $targetPath
                        }
                        $currentPath = $targetPath
                        $navigationAction = 'refresh'
                    }
                    catch {
                        $errorMessage = $_.Exception.Message
                        $navigationAction = 'refresh'
                    }
                }
                'upload' {
                    try {
                        if (-not $AllowFiles) {
                            throw 'Upload is only available when selecting files.'
                        }
                        $uploadedName = [string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'name')
                        $safeName = (($uploadedName -replace '\\', '/') -split '/')[-1].Trim()
                        if (
                            [string]::IsNullOrWhiteSpace($safeName) -or
                            $safeName -in @('.', '..') -or
                            $safeName.IndexOfAny([System.IO.Path]::GetInvalidFileNameChars()) -ge 0
                        ) {
                            throw "The uploaded file name '$uploadedName' is not valid."
                        }
                        if ($normalizedUploadExtensions.Count -gt 0) {
                            $extension = [System.IO.Path]::GetExtension($safeName).ToLowerInvariant()
                            if ($extension -notin $normalizedUploadExtensions) {
                                throw "Uploaded file '$safeName' must end in: $($normalizedUploadExtensions -join ', ')."
                            }
                        }
                        $contentProperty = Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'contentBase64'
                        if ($null -eq $contentProperty) {
                            throw "The uploaded file '$safeName' is missing its content."
                        }
                        $encodedContent = [string]$contentProperty
                        try {
                            $uploadedBytes = [System.Convert]::FromBase64String($encodedContent)
                        }
                        catch {
                            throw "The uploaded file '$safeName' could not be decoded."
                        }
                        if ($uploadedBytes.Length -gt 8388608) {
                            throw "The uploaded file '$safeName' is too large (maximum 8 MB)."
                        }
                        $relativeTarget = if ([string]::IsNullOrWhiteSpace($currentPath)) { $safeName } else { "$currentPath/$safeName" }
                        $writtenPath = Save-SetupRepositoryUploadedFile `
                            -RepositoryRoot $RepositoryRoot `
                            -RelativePath $relativeTarget `
                            -Content $uploadedBytes
                        Add-SetupWebActivity -Text "Uploaded '$writtenPath'." -Tone 'success'
                        Complete-SetupWebPrompt -Message "Uploaded and selected $writtenPath."
                        return $writtenPath
                    }
                    catch {
                        $errorMessage = $_.Exception.Message
                        $navigationAction = 'refresh'
                    }
                }
                'remote-refresh' {
                    try {
                        Sync-SetupRepositoryWorkingTreeFromRemote -RepositoryRoot $RepositoryRoot -Branch $RepositoryBranch
                        Add-SetupWebActivity -Text "Fetched '$RepositoryBranch' and refreshed the repository browser." -Tone 'success'
                    }
                    catch {
                        $errorMessage = "Remote refresh failed: $($_.Exception.Message)"
                    }
                    $navigationAction = 'refresh'
                }
                'refresh' { $navigationAction = 'refresh' }
                'back' { Invoke-SetupWebBackNavigation }
                'cancel' { Invoke-SetupWebCancelNavigation }
            }
            if ($null -ne $navigationAction) { break }
        }
    }
}

function Read-SetupWebYesNo {
    <#
    .SYNOPSIS
        Browser replacement for Read-YesNo.
    .DESCRIPTION
        Returns a boolean. Yes is the default unless DefaultNo is set. Back and Cancel
        follow the same wizard navigation contract as the console prompt.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$Prompt,
        [Parameter()][string[]]$PromptGuidanceLines,
        [Parameter()][string]$PromptGuidanceDocRelativePath,
        [Parameter()][string]$PromptGuidanceRef,
        [Parameter()][switch]$DefaultNo,
        [Parameter()][switch]$OperatorConfirmation
    )

    Write-SetupWebPromptFrame `
        -PromptText $Prompt `
        -PromptKind 'YesNo' `
        -PromptGuidanceLines $PromptGuidanceLines `
        -PromptGuidanceDocRelativePath $PromptGuidanceDocRelativePath `
        -PromptGuidanceRef $PromptGuidanceRef

    $navigation = Get-SetupWebPromptNavigation
    $promptState = Get-SetupWebPromptBase -Kind 'yesno' -Title $Prompt -AllowBack:$navigation.AllowBack -CancelLabel $navigation.CancelLabel
    $promptState['defaultYes'] = (-not $DefaultNo.IsPresent)
    $promptState['operatorConfirmation'] = [bool]$OperatorConfirmation
    $promptStateId = Publish-SetupWebPrompt -Prompt $promptState

    while ($true) {
        $action = Read-SetupWebPromptAction -PromptId $promptStateId
        switch ([string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'action')) {
            'yes' { Complete-SetupWebPrompt; return $true }
            'no' { Complete-SetupWebPrompt; return $false }
            'back' { Invoke-SetupWebBackNavigation }
            'cancel' { Invoke-SetupWebCancelNavigation }
        }
    }
}

function Read-SetupWebMultipleSelection {
    <#
    .SYNOPSIS
        Browser replacement for Select-MultipleFromMenu.
    .DESCRIPTION
        Returns the selected labels in source order. Back follows wizard navigation;
        Cancel returns the original selection without applying edits.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$Title,
        [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$Items,
        [Parameter()][AllowEmptyCollection()][string[]]$SelectedItems = @(),
        [Parameter()][string[]]$PromptGuidanceLines,
        [Parameter()][string]$PromptGuidanceDocRelativePath,
        [Parameter()][string]$PromptGuidanceRef,
        [Parameter()][switch]$PreserveExistingContent
    )

    $choices = Resolve-SetupMultiSelectionChoice -Items $Items -SelectedItems $SelectedItems
    if ($choices.Items.Count -eq 0) {
        return [pscustomobject]@{ Items = @(); Cancelled = $false }
    }

    Write-SetupWebPromptFrame `
        -PromptText $Title `
        -PromptKind 'MultiSelect' `
        -PromptGuidanceLines $PromptGuidanceLines `
        -PromptGuidanceDocRelativePath $PromptGuidanceDocRelativePath `
        -PromptGuidanceRef $PromptGuidanceRef `
        -PreserveExistingContent:$PreserveExistingContent

    $navigation = Get-SetupWebPromptNavigation
    $promptState = Get-SetupWebPromptBase -Kind 'multiselect' -Title $Title -AllowBack:$navigation.AllowBack -CancelLabel $navigation.CancelLabel
    $promptState['items'] = @(
        for ($itemIndex = 0; $itemIndex -lt $choices.Items.Count; $itemIndex++) {
            [ordered]@{
                label    = $choices.Items[$itemIndex]
                selected = $choices.SelectedItems -ccontains $choices.Items[$itemIndex]
            }
        }
    )
    $promptId = Publish-SetupWebPrompt -Prompt $promptState

    while ($true) {
        $action = Read-SetupWebPromptAction -PromptId $promptId
        switch ([string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'action')) {
            'submit' {
                $requestedValues = Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'values'
                $selectedIndices = [System.Collections.Generic.HashSet[int]]::new()
                foreach ($requestedValue in @($requestedValues)) {
                    $selectedIndex = -1
                    if (-not [int]::TryParse([string]$requestedValue, [ref]$selectedIndex) -or
                        $selectedIndex -lt 0 -or $selectedIndex -ge $choices.Items.Count -or
                        -not $selectedIndices.Add($selectedIndex)) {
                        throw 'The browser submitted an invalid multi-selection choice.'
                    }
                }

                Complete-SetupWebPrompt
                return [pscustomobject]@{
                    Items     = @(
                        for ($itemIndex = 0; $itemIndex -lt $choices.Items.Count; $itemIndex++) {
                            if ($selectedIndices.Contains($itemIndex)) {
                                $choices.Items[$itemIndex]
                            }
                        }
                    )
                    Cancelled = $false
                }
            }
            'back' { Invoke-SetupWebBackNavigation }
            'cancel' {
                Complete-SetupWebPrompt
                return [pscustomobject]@{ Items = @($choices.SelectedItems); Cancelled = $true }
            }
        }
    }
}

function Read-SetupWebTextWithDefault {
    <#
    .SYNOPSIS
        Browser replacement for Read-TextWithDefault.
    .DESCRIPTION
        The browser pre-fills the editable field with a nonblank default and offers a
        reset control. Blank input still returns the default, then an allowed empty
        string, otherwise shows a validation message and waits again. Nonblank text is
        trimmed.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$Prompt,
        [Parameter()][string]$DefaultValue,
        [Parameter()][string[]]$PromptGuidanceLines,
        [Parameter()][string]$PromptGuidanceDocRelativePath,
        [Parameter()][string]$PromptGuidanceRef,
        [Parameter()][switch]$AllowEmpty
    )

    $navigation = Get-SetupWebPromptNavigation
    $effectiveDefault = if ([string]::IsNullOrWhiteSpace($DefaultValue)) { $null } else { $DefaultValue }
    $errorMessage = $null

    while ($true) {
        Write-SetupWebPromptFrame `
            -PromptText $Prompt `
            -PromptKind 'Text' `
            -PromptGuidanceLines $PromptGuidanceLines `
            -PromptGuidanceDocRelativePath $PromptGuidanceDocRelativePath `
            -PromptGuidanceRef $PromptGuidanceRef

        $promptState = Get-SetupWebPromptBase -Kind 'text' -Title $Prompt -AllowBack:$navigation.AllowBack -CancelLabel $navigation.CancelLabel
        $promptState['default'] = $effectiveDefault
        $promptState['allowEmpty'] = [bool]$AllowEmpty
        $promptState['valueLabel'] = $Prompt
        if (-not [string]::IsNullOrWhiteSpace($errorMessage)) {
            $promptState['error'] = $errorMessage
        }
        $promptStateId = Publish-SetupWebPrompt -Prompt $promptState

        $submittedValue = $null
        while ($true) {
            $action = Read-SetupWebPromptAction -PromptId $promptStateId
            switch ([string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'action')) {
                'submit' {
                    $submittedValue = [string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'value')
                    break
                }
                'back' { Invoke-SetupWebBackNavigation }
                'cancel' { Invoke-SetupWebCancelNavigation }
            }
            if ($null -ne $submittedValue) {
                break
            }
        }

        if ([string]::IsNullOrWhiteSpace($submittedValue)) {
            if (-not [string]::IsNullOrWhiteSpace($effectiveDefault)) {
                Complete-SetupWebPrompt
                return $effectiveDefault
            }
            if ($AllowEmpty) {
                Complete-SetupWebPrompt
                return ''
            }

            $errorMessage = 'A value is required. Please try again.'
            continue
        }

        Complete-SetupWebPrompt
        return $submittedValue.Trim()
    }
}

function Read-SetupWebMultilineText {
    <#
    .SYNOPSIS
        Browser replacement for Read-MultilineText.
    .DESCRIPTION
        Publishes a textarea prompt so FetchXML and other structured values can span
        lines. The current value is prefilled; blank input keeps it when a default
        exists, returns an allowed empty value, or shows a validation message.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$Prompt,
        [Parameter()][string]$DefaultValue,
        [Parameter()][string[]]$PromptGuidanceLines,
        [Parameter()][string]$PromptGuidanceDocRelativePath,
        [Parameter()][string]$PromptGuidanceRef,
        [Parameter()][switch]$AllowEmpty
    )

    $navigation = Get-SetupWebPromptNavigation
    $effectiveDefault = if ([string]::IsNullOrWhiteSpace($DefaultValue)) { $null } else { $DefaultValue }
    $errorMessage = $null

    while ($true) {
        Write-SetupWebPromptFrame `
            -PromptText $Prompt `
            -PromptKind 'Multiline' `
            -PromptGuidanceLines $PromptGuidanceLines `
            -PromptGuidanceDocRelativePath $PromptGuidanceDocRelativePath `
            -PromptGuidanceRef $PromptGuidanceRef

        $promptState = Get-SetupWebPromptBase -Kind 'multiline' -Title $Prompt -AllowBack:$navigation.AllowBack -CancelLabel $navigation.CancelLabel
        $promptState['default'] = $effectiveDefault
        $promptState['allowEmpty'] = [bool]$AllowEmpty
        $promptState['valueLabel'] = $Prompt
        if (-not [string]::IsNullOrWhiteSpace($errorMessage)) {
            $promptState['error'] = $errorMessage
        }
        $promptStateId = Publish-SetupWebPrompt -Prompt $promptState

        $submittedValue = $null
        while ($true) {
            $action = Read-SetupWebPromptAction -PromptId $promptStateId
            switch ([string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'action')) {
                'submit' {
                    $submittedValue = [string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'value')
                    break
                }
                'back' { Invoke-SetupWebBackNavigation }
                'cancel' { Invoke-SetupWebCancelNavigation }
            }
            if ($null -ne $submittedValue) {
                break
            }
        }

        if ([string]::IsNullOrWhiteSpace($submittedValue)) {
            if (-not [string]::IsNullOrWhiteSpace($effectiveDefault)) {
                Complete-SetupWebPrompt
                return $effectiveDefault
            }
            if ($AllowEmpty) {
                Complete-SetupWebPrompt
                return ''
            }
            $errorMessage = 'A value is required. Please try again.'
            continue
        }

        Complete-SetupWebPrompt
        return $submittedValue.Trim()
    }
}

function Read-SetupWebSecretText {
    <#
    .SYNOPSIS
        Browser replacement for Read-SecretText.
    .DESCRIPTION
        The value is never published or logged; the prompt only marks the input as
        secret. Nonblank input keeps whitespace. Blank input retries unless AllowEmpty.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$Prompt,
        [Parameter()][string[]]$PromptGuidanceLines,
        [Parameter()][string]$PromptGuidanceDocRelativePath,
        [Parameter()][string]$PromptGuidanceRef,
        [Parameter()][switch]$AllowEmpty
    )

    $navigation = Get-SetupWebPromptNavigation
    $errorMessage = $null

    while ($true) {
        Write-SetupWebPromptFrame `
            -PromptText $Prompt `
            -PromptKind 'Secret' `
            -PromptGuidanceLines $PromptGuidanceLines `
            -PromptGuidanceDocRelativePath $PromptGuidanceDocRelativePath `
            -PromptGuidanceRef $PromptGuidanceRef

        $promptState = Get-SetupWebPromptBase -Kind 'secret' -Title $Prompt -AllowBack:$navigation.AllowBack -CancelLabel $navigation.CancelLabel
        $promptState['allowEmpty'] = [bool]$AllowEmpty
        $promptState['valueLabel'] = $Prompt
        if (-not [string]::IsNullOrWhiteSpace($errorMessage)) {
            $promptState['error'] = $errorMessage
        }
        $promptStateId = Publish-SetupWebPrompt -Prompt $promptState

        $submittedValue = $null
        while ($true) {
            $action = Read-SetupWebPromptAction -PromptId $promptStateId
            switch ([string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'action')) {
                'submit' {
                    $submittedValue = [string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'value')
                    break
                }
                'back' { Invoke-SetupWebBackNavigation }
                'cancel' { Invoke-SetupWebCancelNavigation }
            }
            if ($null -ne $submittedValue) {
                break
            }
        }

        if ([string]::IsNullOrWhiteSpace($submittedValue)) {
            if ($AllowEmpty) {
                Complete-SetupWebPrompt
                return ''
            }

            $errorMessage = 'A value is required. Please try again.'
            continue
        }

        Complete-SetupWebPrompt
        return $submittedValue
    }
}

function Show-SetupWebStatusBar {
    # Browser layout owns prompt hints, so the console status bar is a no-op.
    [CmdletBinding()]
    param(
        [Parameter()][ValidateSet('Menu', 'Text', 'YesNo', 'Secret', 'Multiline', 'MultiSelect', 'Diff')][string]$PromptKind = 'Text',
        [Parameter()][switch]$SearchEnabled,
        [Parameter()][string]$StatusDetail
    )

    [void]$PromptKind
    [void]$SearchEnabled
    [void]$StatusDetail
}

function Clear-SetupWebStatusBar {
    # Browser layout owns prompt hints, so clearing the console status bar is a no-op.
    [CmdletBinding()]
    param()
}

function Wait-SetupWebAcknowledgement {
    # Browser replacement for Wait-ForUserAcknowledgement.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Message,
        [Parameter()][string]$ContinueLabel = 'Continue'
    )

    $navigation = Get-SetupWebPromptNavigation
    $prompt = Get-SetupWebPromptBase -Kind 'notice' -Title $Message -AllowBack:$navigation.AllowBack -CancelLabel $navigation.CancelLabel
    $prompt['continueLabel'] = $ContinueLabel
    $promptId = Publish-SetupWebPrompt -Prompt $prompt

    while ($true) {
        $action = Read-SetupWebPromptAction -PromptId $promptId
        switch ([string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'action')) {
            'continue' { Complete-SetupWebPrompt; return }
            'back' { Invoke-SetupWebBackNavigation }
            'cancel' { Invoke-SetupWebCancelNavigation }
        }
    }
}

function ConvertFrom-SetupWebMarkup {
    # Converts escaped Spectre markup to plain text for the browser log.
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowNull()][AllowEmptyString()][string]$Text
    )

    if ([string]::IsNullOrEmpty($Text)) {
        return ''
    }

    $markerOpen = [char]1
    $markerClose = [char]2
    $value = $Text.Replace('[[', [string]$markerOpen).Replace(']]', [string]$markerClose)
    $value = [regex]::Replace($value, '\[[a-zA-Z0-9# _/]+\]', '')
    return $value.Replace([string]$markerOpen, '[').Replace([string]$markerClose, ']')
}

function Show-SetupWebActivityOutputPanel {
    <#
    .SYNOPSIS
        Adds captured operation output to the browser activity drawer.
    .PARAMETER Lines
        Spectre markup or plain lines; markup is stripped for display.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Heading,
        [Parameter()][string[]]$Lines,
        [Parameter()][int]$MaxLines = 12
    )

    $effectiveLines = @($Lines | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object { ConvertFrom-SetupWebMarkup -Text $_ })
    if ($effectiveLines.Count -eq 0) {
        Add-SetupWebActivity -Text "$Heading - no additional output." -Tone 'muted'
        return
    }

    if ($effectiveLines.Count -gt $MaxLines) {
        $hiddenCount = $effectiveLines.Count - $MaxLines
        Add-SetupWebActivity -Text "$Heading - $hiddenCount earlier line(s) omitted." -Tone 'muted'
        $effectiveLines = @($effectiveLines[($effectiveLines.Count - $MaxLines)..($effectiveLines.Count - 1)])
    }

    foreach ($line in $effectiveLines) {
        Add-SetupWebActivity -Text $line -Tone 'info'
    }
}

function Write-SetupWebHost {
    <#
    .SYNOPSIS
        Mirrors console output into the browser activity drawer.
    .DESCRIPTION
        Installed as Write-Host only in web mode. The original cmdlet still receives
        every call, so the terminal remains a complete fallback log. No user input or
        secret value is passed through this function by the setup prompts.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Position = 0, ValueFromRemainingArguments = $true)][object[]]$Object,
        [Parameter()][switch]$NoNewline,
        [Parameter()][object]$Separator,
        [Parameter()][ConsoleColor]$ForegroundColor,
        [Parameter()][ConsoleColor]$BackgroundColor
    )

    $null = $NoNewline
    $null = $BackgroundColor
    $separatorText = if ($PSBoundParameters.ContainsKey('Separator') -and $null -ne $Separator) { [string]$Separator } else { ' ' }
    if ($null -ne $Object) {
        $text = (@($Object) | ForEach-Object { [string]$_ }) -join $separatorText
        if (-not [string]::IsNullOrWhiteSpace($text)) {
            $tone = switch ([string]$ForegroundColor) {
                'Red' { 'error' }
                'Yellow' { 'warn' }
                'Green' { 'success' }
                'DarkGray' { 'muted' }
                default { 'info' }
            }
            Add-SetupWebActivity -Text $text -Tone $tone
        }
    }

    Microsoft.PowerShell.Utility\Write-Host @PSBoundParameters
}

function Show-SetupWebMetricCard {
    # Captures Spectre metric cards as a browser metrics block.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][array]$Cards
    )

    $filteredCards = @($Cards | Where-Object { $null -ne $_ })
    if ($filteredCards.Count -eq 0) {
        return
    }

    $metricCards = @(
        foreach ($card in $filteredCards) {
            if ($card -is [System.Collections.IDictionary]) {
                [ordered]@{
                    label  = [string]$card['Label']
                    value  = [string]$card['Value']
                    detail = [string]$card['Detail']
                }
            }
            else {
                [ordered]@{
                    label  = [string]$card.Label
                    value  = [string]$card.Value
                    detail = [string]$card.Detail
                }
            }
        }
    )

    Add-SetupWebContentBlock -Block ([ordered]@{
            type    = 'metrics'
            heading = 'Overview'
            cards   = $metricCards
        })
}

function Show-SetupWebKeyValueSummaryTable {
    # Captures a key/value table for the next prompt or review screen.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Values,
        [Parameter()][string]$Heading = 'Summary'
    )

    $entries = @(
        foreach ($entry in $Values.GetEnumerator()) {
            [ordered]@{
                label = [string]$entry.Key
                value = [string]$entry.Value
            }
        }
    )

    Add-SetupWebContentBlock -Block ([ordered]@{
            type    = 'keyvalue'
            heading = $Heading
            values  = $entries
        })
}

function Show-SetupWebBranchEnvironmentMappingTable {
    # Projects branch state the same way the console table does, without Spectre.
    [CmdletBinding()]
    param(
        [Parameter()][array]$BranchMappings
    )

    $items = @($BranchMappings)
    if ($items.Count -eq 0) {
        Add-SetupWebContentBlock -Block ([ordered]@{
                type    = 'table'
                heading = 'Branch environment mappings'
                columns = @('Branch', 'DEV environment', 'Deployment environments', 'BUILD validation')
                rows    = @()
            })
        return
    }

    $rows = @(
        foreach ($mapping in $items) {
            $devEnvironment = Get-BranchSetupDevEnvironment -BranchState $mapping
            $devEnvironmentLabel = '<none>'
            if ($devEnvironment) {
                foreach ($propertyName in @('ShortName', 'FriendlyName', 'Name', 'Url')) {
                    if ($devEnvironment.PSObject.Properties.Name -contains $propertyName -and
                        -not [string]::IsNullOrWhiteSpace([string]$devEnvironment.$propertyName)) {
                        $devEnvironmentLabel = [string]$devEnvironment.$propertyName
                        break
                    }
                }
            }

            $environmentNames = @($mapping.Environments | ForEach-Object {
                    if ($null -eq $_) { return }
                    if ($_.PSObject.Properties.Name -contains 'ShortName' -and -not [string]::IsNullOrWhiteSpace([string]$_.ShortName)) {
                        [string]$_.ShortName
                    }
                    else {
                        [string]$_.FriendlyName
                    }
                } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })

            $buildValidationLabel = 'Disabled'
            if ($mapping.PSObject.Properties.Name -contains 'BuildValidationEnabled' -and $mapping.BuildValidationEnabled) {
                $buildValidationLabel = [string]$mapping.BuildValidationEnvironmentName
                if ([string]::IsNullOrWhiteSpace($buildValidationLabel)) {
                    $buildValidationLabel = 'Enabled'
                }
                if ($mapping.PSObject.Properties.Name -contains 'BuildValidationBaselineRelease' -and
                    -not [string]::IsNullOrWhiteSpace([string]$mapping.BuildValidationBaselineRelease)) {
                    $buildValidationLabel += " (baseline: $([string]$mapping.BuildValidationBaselineRelease))"
                }
            }

            , @(
                [string]$mapping.BranchName
                $devEnvironmentLabel
                $(if ($environmentNames.Count -gt 0) { $environmentNames -join ', ' } else { '<none>' })
                $buildValidationLabel
            )
        }
    )

    Add-SetupWebContentBlock -Block ([ordered]@{
            type    = 'table'
            heading = 'Branch environment mappings'
            columns = @('Branch', 'DEV environment', 'Deployment environments', 'BUILD validation')
            rows    = $rows
        })
}

function Show-SetupWebDataEntriesTable {
    # Captures the data job plan as a browser table without running the console renderer.
    [CmdletBinding()]
    param([Parameter()][AllowEmptyCollection()][object[]]$Entries = @())

    $items = @($Entries)
    $rows = @(
        foreach ($entry in $items) {
            , @(
                (Get-SetupDataJobName -Entry $entry)
                (Get-SetupDataTableName -Entry $entry)
                (Get-SetupDataEntryPath -Entry $entry)
                (Get-SetupDataRemovalLabel -Entry $entry)
                (Get-SetupDataDependencyLabel -Entry $entry)
            )
        }
    )

    Add-SetupWebContentBlock -Block ([ordered]@{
            type    = 'table'
            heading = 'Configuration data'
            columns = @('Job', 'Table', 'Folder', 'Removal', 'Depends on')
            rows    = $rows
        })
}

function Show-SetupWebEnvironmentConfigurationTable {
    # Captures the environment plan as a browser table without credential secrets.
    [CmdletBinding()]
    param(
        [Parameter()][array]$EnvironmentConfigurations
    )

    $items = @($EnvironmentConfigurations)
    if ($items.Count -eq 0) {
        Add-SetupWebContentBlock -Block ([ordered]@{
                type    = 'table'
                heading = 'Environment plan'
                columns = @('Short name', 'Friendly name', 'Environment', 'Credential', 'Service account', 'Service account BU')
                rows    = @()
            })
        return
    }

    $rows = @(
        foreach ($environment in $items) {
            $serviceAccount = if ($environment.PSObject.Properties.Name -contains 'ServiceAccountUPN') { [string]$environment.ServiceAccountUPN } else { '' }
            $serviceAccountBusinessUnit = [string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'ServiceAccountBusinessUnit')
            if ([string]::IsNullOrWhiteSpace($serviceAccountBusinessUnit)) {
                $serviceAccountBusinessUnit = 'Root (default)'
            }
            $environmentTarget = [string]$environment.Url
            if ([string]::IsNullOrWhiteSpace($environmentTarget)) {
                $environmentTarget = [string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'PowerPlatformEnvironmentId')
            }
            , @(
                [string]$environment.ShortName
                [string]$environment.FriendlyName
                $environmentTarget
                (Get-CredentialSummaryText -Credentials $environment.Credentials)
                $serviceAccount
                $serviceAccountBusinessUnit
            )
        }
    )

    $block = [ordered]@{
        type    = 'table'
        heading = 'Environment plan'
        columns = @('Short name', 'Friendly name', 'Environment', 'Credential', 'Service account', 'Service account BU')
        rows    = $rows
    }
    $warnings = @(Get-EnvironmentIdentityReuseWarning -EnvironmentConfigurations $items)
    if ($warnings.Count -gt 0) {
        $block['note'] = (($warnings | ForEach-Object { "Warning: $_" }) -join ' ')
    }
    Add-SetupWebContentBlock -Block $block
}

function Show-SetupWebFilePreview {
    # Captures generated file content as a browser file block.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][AllowEmptyString()][string]$Content
    )

    Add-SetupWebContentBlock -Block ([ordered]@{
            type    = 'file'
            heading = $Path
            path    = $Path
            content = $Content.TrimEnd("`r", "`n")
        })
}

function Get-SetupWebWizardStepView {
    <#
    .SYNOPSIS
        Projects one setup wizard step into the browser card model.
    .DESCRIPTION
        Evaluates summaries and sub-item script blocks exactly when the board renders.
        Unavailable steps stay clickable so the wizard can explain the prerequisite
        instead of hiding the reason.
    .OUTPUTS
        System.Collections.Specialized.OrderedDictionary
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)][object]$Step,
        [Parameter(Mandatory)][int]$Index,
        [Parameter(Mandatory)][bool]$Complete,
        [Parameter(Mandatory)][bool]$Locked,
        [Parameter(Mandatory)][int]$FurthestStepIndex,
        [Parameter(Mandatory)][bool]$RequireSequentialSteps,
        [Parameter(Mandatory)][int]$CurrentStepIndex
    )

    $properties = @($Step.PSObject.Properties.Name)
    $isOptional = $properties -contains 'IsOptional' -and [bool]$Step.IsOptional
    $lockedAfterCompletion = (
        $properties -contains 'LockAfterCompletion' -and
        [bool]$Step.LockAfterCompletion -and
        $Complete
    )
    $isBlocked = $RequireSequentialSteps -and $Index -gt ($FurthestStepIndex + 1)
    $isLocked = $Locked -or $lockedAfterCompletion
    $unavailableReason = Get-SetupWizardStepUnavailableReason -Step $Step
    $unavailableWarning = Get-SetupWizardStepUnavailableWarning -Step $Step
    $isUnavailable = -not [string]::IsNullOrWhiteSpace($unavailableReason)
    $isAvailable = -not $isLocked -and -not $isBlocked -and -not $isUnavailable

    $subItems = @()
    if ($properties -contains 'SubItems') {
        $subItemsValue = $Step.SubItems
        if ($subItemsValue -is [scriptblock]) {
            $subItems = @(& $subItemsValue)
        }
        elseif ($null -ne $subItemsValue) {
            $subItems = @($subItemsValue)
        }
    }

    $subItemViews = @()
    for ($subIndex = 0; $subIndex -lt $subItems.Count; $subIndex++) {
        $subItem = $subItems[$subIndex]
        if ($null -eq $subItem) {
            throw "Setup step '$([string]$Step.Name)' returned a null SubItems entry."
        }

        $subProperties = @($subItem.PSObject.Properties.Name)
        if (
            $subProperties -notcontains 'Label' -or
            $subProperties -notcontains 'Depth' -or
            $subProperties -notcontains 'Target'
        ) {
            throw "Setup step '$([string]$Step.Name)' SubItems must have Label, Depth, and Target properties."
        }

        $subLabel = [string]$subItem.Label
        $subDepth = [int]$subItem.Depth
        if ([string]::IsNullOrWhiteSpace($subLabel) -or $subDepth -lt 1 -or $null -eq $subItem.Target) {
            throw "Setup step '$([string]$Step.Name)' returned an invalid SubItems entry."
        }

        $entryId = '{0}:{1}' -f $Index, $subIndex
        if ($null -eq (Get-Variable -Name 'SetupWebWizardSubItemTargets' -Scope Script -ValueOnly -ErrorAction SilentlyContinue)) {
            $script:SetupWebWizardSubItemTargets = @{}
        }
        $script:SetupWebWizardSubItemTargets[$entryId] = $subItem.Target
        $subItemViews += [ordered]@{
            id    = $entryId
            label = $subLabel
            depth = $subDepth
            icon  = [string](Get-OptionalObjectPropertyValue -InputObject $subItem -PropertyName 'Icon')
        }
    }

    $summaryText = $null
    if ($subItemViews.Count -eq 0 -and $properties -contains 'Summary') {
        $summaryValue = $Step.Summary
        if ($summaryValue -is [scriptblock]) {
            $summaryValue = @(& $summaryValue) -join ', '
        }
        elseif ($summaryValue -is [array]) {
            $summaryValue = $summaryValue -join ', '
        }
        if (-not [string]::IsNullOrWhiteSpace([string]$summaryValue)) {
            $summaryText = [string]$summaryValue
        }
    }
    # Optional steps are never presented as the next step or as complete, so they cannot
    # look like required work.
    $showComplete = $Complete -and -not $isOptional
    $isCurrent = ($Index -eq $CurrentStepIndex) -and -not $isOptional
    $summaryText = if ([string]::IsNullOrWhiteSpace($summaryText)) {
        if ($subItemViews.Count -gt 0) { '' } elseif ($Complete) { if ($isOptional) { 'Configured' } else { 'Complete' } } else { 'Not configured' }
    }
    else {
        ([string]$summaryText -replace '\s+', ' ').Trim()
    }

    $warningText = ''
    if ($properties -contains 'Warning' -and $Step.Warning) {
        $warningValue = $Step.Warning
        if ($warningValue -is [scriptblock]) {
            $warningValue = & $warningValue
        }
        $warningText = @(
            foreach ($warningItem in @($warningValue)) {
                $normalizedWarning = ([string]$warningItem -replace '\s+', ' ').Trim()
                if (-not [string]::IsNullOrWhiteSpace($normalizedWarning)) {
                    $normalizedWarning
                }
            }
        ) -join ' '
    }

    $noteText = ''
    if ($isUnavailable) {
        if (-not [string]::IsNullOrWhiteSpace($unavailableWarning)) {
            $warningText = if ([string]::IsNullOrWhiteSpace($warningText)) { $unavailableWarning } else { "$warningText $unavailableWarning" }
        }
        else {
            $noteText = $unavailableReason
        }
    }
    $status = if (-not [string]::IsNullOrWhiteSpace($warningText)) {
        'warning'
    }
    elseif ($isUnavailable -or $isLocked -or $isBlocked) {
        'blocked'
    }
    elseif ($showComplete) {
        'complete'
    }
    elseif ($isCurrent) {
        'active'
    }
    else {
        'pending'
    }
    $statusLabel = if ($isUnavailable) {
        if (-not [string]::IsNullOrWhiteSpace($warningText)) { 'Warning' } else { 'Unavailable' }
    }
    elseif (-not [string]::IsNullOrWhiteSpace($warningText)) {
        if ($warningText -match '^Recommended') { 'Recommended' } else { 'Warning' }
    }
    elseif ($isLocked) {
        'Locked'
    }
    elseif ($isBlocked) {
        'Earlier steps first'
    }
    elseif ($showComplete) {
        'Complete'
    }
    elseif ($isCurrent) {
        'Next'
    }
    elseif ($isOptional) {
        ''
    }
    else {
        'Not started'
    }

    $helpText = ''
    if ($properties -contains 'Help' -and $Step.Help) {
        $helpValue = $Step.Help
        if ($helpValue -is [scriptblock]) { $helpValue = & $helpValue }
        $helpText = ([string]$helpValue -replace '\s+', ' ').Trim()
    }

    return [ordered]@{
        index       = $Index
        name        = [string]$Step.Name
        help        = $helpText
        summary     = $summaryText
        complete    = $showComplete
        active      = $isCurrent
        locked      = $isLocked
        blocked     = $isBlocked
        available   = $isAvailable
        status      = $status
        statusLabel = $statusLabel
        note        = $noteText
        warning     = $warningText
        subItems    = @($subItemViews)
    }
}

function Get-SetupWebWizardView {
    <#
    .SYNOPSIS
        Builds the serializable step-board model used by the browser wizard.
    .OUTPUTS
        System.Collections.Specialized.OrderedDictionary
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)][string]$Title,
        [Parameter(Mandatory)][array]$Steps,
        [Parameter(Mandatory)][bool[]]$CompletedSteps,
        [Parameter(Mandatory)][bool[]]$LockedSteps,
        [Parameter(Mandatory)][int]$FurthestStepIndex,
        [Parameter(Mandatory)][int]$CurrentStepIndex,
        [Parameter(Mandatory)][bool]$RequireSequentialSteps,
        [Parameter()][object[]]$Actions = @(),
        [Parameter()][string]$Notice,
        [Parameter()][ValidateSet('info', 'error')][string]$NoticeTone = 'info'
    )

    $script:SetupWebWizardSubItemTargets = @{}
    $stepViews = [System.Collections.Generic.List[object]]::new()
    $menuActions = [System.Collections.Generic.List[object]]::new()
    for ($stepIndex = 0; $stepIndex -lt $Steps.Count; $stepIndex++) {
        $stepView = Get-SetupWebWizardStepView `
            -Step $Steps[$stepIndex] `
            -Index $stepIndex `
            -Complete $CompletedSteps[$stepIndex] `
            -Locked $LockedSteps[$stepIndex] `
            -FurthestStepIndex $FurthestStepIndex `
            -RequireSequentialSteps $RequireSequentialSteps `
            -CurrentStepIndex $CurrentStepIndex
        $stepProperties = @($Steps[$stepIndex].PSObject.Properties.Name)
        if ($stepProperties -contains 'WebMenuAction' -and [bool]$Steps[$stepIndex].WebMenuAction) {
            $disabledReason = ''
            if (-not $stepView.available) {
                if ($stepProperties -contains 'WebMenuActionDisabledReason' -and
                    -not [string]::IsNullOrWhiteSpace([string]$Steps[$stepIndex].WebMenuActionDisabledReason)) {
                    $disabledReason = [string]$Steps[$stepIndex].WebMenuActionDisabledReason
                }
                elseif (-not [string]::IsNullOrWhiteSpace([string]$stepView.warning) -and [string]$stepView.statusLabel -eq 'Unavailable') {
                    $disabledReason = [string]$stepView.warning
                }
                elseif ($stepView.status -eq 'blocked') {
                    $disabledReason = 'Complete earlier setup steps before choosing this action.'
                }
                else {
                    $disabledReason = 'This action is unavailable.'
                }
            }
            $menuActions.Add([ordered]@{
                    index   = $stepIndex
                    label   = [string]$Steps[$stepIndex].Name
                    enabled = [bool]$stepView.available
                    reason  = $disabledReason
                })
        }
        else {
            $stepViews.Add($stepView)
        }
    }

    $blockingStepNames = @(
        for ($stepIndex = 0; $stepIndex -lt $Steps.Count; $stepIndex++) {
            $stepProperties = @($Steps[$stepIndex].PSObject.Properties.Name)
            if (
                -not $CompletedSteps[$stepIndex] -and
                ($stepProperties -notcontains 'IsOptional' -or -not [bool]$Steps[$stepIndex].IsOptional)
            ) {
                [string]$Steps[$stepIndex].Name
            }
        }
    )
    $warningSummaries = @(
        foreach ($stepView in $stepViews) {
            if (-not [string]::IsNullOrWhiteSpace([string]$stepView.warning)) {
                "$($stepView.name): $($stepView.warning)"
            }
        }
    )

    return [ordered]@{
        title       = $Title
        steps       = $stepViews.ToArray()
        menuActions = $menuActions.ToArray()
        blockingSteps = @($blockingStepNames)
        warnings    = $warningSummaries
        actions     = @($Actions)
        notice      = $Notice
        noticeTone  = $NoticeTone
    }
}

function Write-SetupWebWizardFailure {
    # Turns a step, preview or apply failure into a board notice plus activity details.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Context,
        [Parameter(Mandatory)][System.Management.Automation.ErrorRecord]$ErrorRecord
    )

    $detail = "$($ErrorRecord.Exception.GetType().Name): $($ErrorRecord.Exception.Message)"
    $script:SetupWebWizardNotice = "$Context - $detail"
    Add-SetupWebActivity -Text $Context -Tone 'error'
    Add-SetupWebActivity -Text $detail -Tone 'error'
    if ($ErrorRecord.InvocationInfo -and $ErrorRecord.InvocationInfo.PositionMessage) {
        Add-SetupWebActivity -Text $ErrorRecord.InvocationInfo.PositionMessage.Trim() -Tone 'muted'
    }
}

function Write-SetupWebWizardApplyFailure {
    # Keeps the existing apply-failure entry point and wording.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$OperationName,
        [Parameter(Mandatory)][System.Management.Automation.ErrorRecord]$ErrorRecord
    )

    Write-SetupWebWizardFailure -Context "Apply failed: $OperationName" -ErrorRecord $ErrorRecord
}

function Set-SetupCopilotWizardOverview {
    <#
    .SYNOPSIS
        Stores the full guided-setup overview exposed to the assistant on every screen.
    .DESCRIPTION
        Summarizes complete steps, completion/lock state, nested items and preview/apply
        readiness without including secret values or executable targets. The assistant
        can use it to stay oriented across the whole new or modify setup while each
        individual screen still supplies its own choices.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Stores the current in-memory setup overview for assistant context.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Title,
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Steps,
        [Parameter(Mandatory)][AllowEmptyCollection()][bool[]]$CompletedSteps,
        [Parameter(Mandatory)][AllowEmptyCollection()][bool[]]$LockedSteps,
        [Parameter()][int]$FurthestStepIndex = -1,
        [Parameter()][int]$ActiveStepIndex = -1,
        [Parameter()][switch]$RequireSequentialSteps,
        [Parameter()][bool]$PreviewReady = $false,
        [Parameter()][bool]$CanPreview = $false,
        [Parameter()][bool]$CanApply = $false,
        [Parameter()][switch]$ReturnToCaller
    )

    $stepItems = [System.Collections.Generic.List[object]]::new()
    $remainingSteps = [System.Collections.Generic.List[string]]::new()
    $completedCount = 0
    for ($stepIndex = 0; $stepIndex -lt $Steps.Count; $stepIndex++) {
        $step = $Steps[$stepIndex]
        $stepProperties = @($step.PSObject.Properties.Name)
        $helpText = ''
        if ($stepProperties -contains 'Help' -and $step.Help) {
            $helpValue = $step.Help
            if ($helpValue -is [scriptblock]) { $helpValue = & $helpValue }
            $helpText = ([string]$helpValue -replace '\s+', ' ').Trim()
        }
        $subItems = [System.Collections.Generic.List[object]]::new()
        if ($stepProperties -contains 'SubItems' -and $null -ne $step.SubItems) {
            try {
                $subItemsValue = $step.SubItems
                $entries = if ($subItemsValue -is [scriptblock]) { @(& $subItemsValue) } else { @($subItemsValue) }
                foreach ($entry in $entries) {
                    if ($null -eq $entry) { continue }
                    $entryLabel = [string](Get-OptionalObjectPropertyValue -InputObject $entry -PropertyName 'Label')
                    $entryDepth = [int](Get-OptionalObjectPropertyValue -InputObject $entry -PropertyName 'Depth')
                    if ([string]::IsNullOrWhiteSpace($entryLabel) -or $entryDepth -lt 1) { continue }
                    $subItems.Add([ordered]@{ label = $entryLabel; depth = $entryDepth })
                }
            }
            catch {
                Write-Verbose "Could not describe nested setup entries for the assistant: $($_.Exception.Message)"
            }
        }
        $isOptional = $stepProperties -contains 'IsOptional' -and [bool]$step.IsOptional
        $complete = $stepIndex -lt $CompletedSteps.Count -and [bool]$CompletedSteps[$stepIndex]
        $lockedAfterCompletion = $stepProperties -contains 'LockAfterCompletion' -and [bool]$step.LockAfterCompletion -and $complete
        $locked = ($stepIndex -lt $LockedSteps.Count -and [bool]$LockedSteps[$stepIndex]) -or $lockedAfterCompletion
        $blocked = [bool]$RequireSequentialSteps -and $stepIndex -gt ($FurthestStepIndex + 1)
        $summaryText = ''
        if ($subItems.Count -eq 0 -and $stepProperties -contains 'Summary' -and $null -ne $step.Summary) {
            try {
                $summaryValue = $step.Summary
                if ($summaryValue -is [scriptblock]) { $summaryValue = @(& $summaryValue) -join ', ' }
                elseif ($summaryValue -is [array]) { $summaryValue = $summaryValue -join ', ' }
                if (-not [string]::IsNullOrWhiteSpace([string]$summaryValue)) {
                    $summaryText = ([string]$summaryValue -replace '\s+', ' ').Trim()
                }
            }
            catch {
                Write-Verbose "Could not describe setup step summary for the assistant: $($_.Exception.Message)"
            }
        }
        if ([string]::IsNullOrWhiteSpace($summaryText)) {
            $summaryText = if ($subItems.Count -gt 0) { '' } elseif ($complete) { if ($isOptional) { 'Configured' } else { 'Complete' } } else { 'Not configured' }
        }
        $warningText = ''
        if ($stepProperties -contains 'Warning' -and $step.Warning) {
            try {
                $warningValue = $step.Warning
                if ($warningValue -is [scriptblock]) { $warningValue = & $warningValue }
                $warningText = @(
                    foreach ($warningItem in @($warningValue)) {
                        $normalizedWarning = ([string]$warningItem -replace '\s+', ' ').Trim()
                        if (-not [string]::IsNullOrWhiteSpace($normalizedWarning)) { $normalizedWarning }
                    }
                ) -join ' '
            }
            catch {
                Write-Verbose "Could not describe setup step warning for the assistant: $($_.Exception.Message)"
            }
        }
        $showComplete = $complete -and -not $isOptional
        $isCurrent = ($stepIndex -eq $ActiveStepIndex) -and -not $isOptional
        $status = if (-not [string]::IsNullOrWhiteSpace($warningText)) {
            'warning'
        }
        elseif ($locked -or $blocked) {
            'blocked'
        }
        elseif ($showComplete) {
            'complete'
        }
        elseif ($isCurrent) {
            'active'
        }
        else {
            'pending'
        }
        $statusLabel = if (-not [string]::IsNullOrWhiteSpace($warningText)) {
            if ($warningText -match '^Recommended') { 'Recommended' } else { 'Warning' }
        }
        elseif ($locked) {
            'Locked'
        }
        elseif ($blocked) {
            'Earlier steps first'
        }
        elseif ($showComplete) {
            'Complete'
        }
        elseif ($isCurrent) {
            'Next'
        }
        elseif ($isOptional) {
            ''
        }
        else {
            'Not started'
        }
        if ($complete) {
            $completedCount++
        }
        elseif (-not $isOptional) {
            $remainingSteps.Add([string]$step.Name)
        }
        $stepItems.Add([ordered]@{
                name        = [string]$step.Name
                help        = $helpText
                summary     = $summaryText
                status      = $status
                statusLabel = $statusLabel
                warning     = $warningText
                complete    = $complete
                locked      = $locked
                blocked     = $blocked
                available   = (-not $locked -and -not $blocked)
                optional    = $isOptional
                current     = $isCurrent
                subItems    = @($subItems.ToArray())
            })
    }
    $activeStepName = if ($ActiveStepIndex -ge 0 -and $ActiveStepIndex -lt $Steps.Count) { [string]$Steps[$ActiveStepIndex].Name } else { '' }
    $mode = if ($ReturnToCaller) { 'nested' } else { [string]$script:SetupCopilotSetupMode }
    if ([string]::IsNullOrWhiteSpace($mode)) {
        $repositoryRoot = Get-SetupCopilotRepositoryRoot
        if (-not [string]::IsNullOrWhiteSpace($repositoryRoot) -and (Test-Path -LiteralPath (Join-Path $repositoryRoot 'alm-config.psd1') -PathType Leaf)) { $mode = 'modify' }
        elseif (-not [string]::IsNullOrWhiteSpace($repositoryRoot)) { $mode = 'new' }
        else { $mode = 'setup' }
    }
    $overview = [ordered]@{
        mode                     = $mode
        title                    = $Title
        activeStepIndex          = $ActiveStepIndex
        activeStep               = $activeStepName
        steps                    = @($stepItems.ToArray())
        progress                 = [ordered]@{
            completed      = $completedCount
            total          = $Steps.Count
            remainingSteps = @($remainingSteps.ToArray())
        }
        sequential               = [bool]$RequireSequentialSteps
        previewReady             = [bool]$PreviewReady
        canPreview               = [bool]$CanPreview
        canApply                 = [bool]$CanApply
        returnToCaller           = [bool]$ReturnToCaller
        hasExistingConfiguration = (-not [string]::IsNullOrWhiteSpace((Get-SetupCopilotRepositoryRoot)) -and (Test-Path -LiteralPath (Join-Path (Get-SetupCopilotRepositoryRoot) 'alm-config.psd1') -PathType Leaf))
    }
    $webHost = Get-SetupWebHost
    if ($null -ne $webHost) {
        $provider = [string](Get-OptionalObjectPropertyValue -InputObject $webHost -PropertyName 'Provider')
        if (-not [string]::IsNullOrWhiteSpace($provider)) { $overview['provider'] = $provider }
    }
    $script:SetupCopilotSetupOverview = $overview
}

function Complete-SetupWebCopilotDeferredPlan {
    # Records the real outcome of a deferred board action after the wizard has run it.
    [CmdletBinding()]
    param(
        [AllowNull()][object]$Pending,
        [Parameter(Mandatory)][ValidateSet('completed', 'failed')][string]$Status,
        [Parameter()][AllowEmptyString()][string]$Message = ''
    )

    if ($null -eq $Pending) { return }
    $agentActive = [bool]$script:SetupCopilotUiState.agentActive
    $summary = if ([string]::IsNullOrWhiteSpace($Message)) { [string]$Pending.Summary } else { $Message }
    if ($Status -eq 'completed') {
        if ($agentActive) {
            Add-SetupCopilotMessage -Role 'assistant' -Text ('Agent action: ' + [string]$Pending.Summary + '.') -Kind 'action'
        }
        else {
            Add-SetupCopilotMessage -Role 'assistant' -Text ('Approved plan step accepted: ' + [string]$Pending.Summary + '.') -Kind 'action'
        }
        Set-SetupCopilotUiState -Status (Get-SetupCopilotIdleStatus) -ClearPlan -Notice '' -LastPlan ([ordered]@{
                id      = [string]$Pending.Token
                status  = 'completed'
                message = [string]$Pending.Summary
            })
        if ($agentActive) { Set-SetupCopilotAgentContinuationReady }
    }
    else {
        Add-SetupCopilotMessage -Role 'assistant' -Text ('The plan stopped. ' + $summary) -Kind 'error'
        Stop-SetupCopilotAgentRun
        Set-SetupCopilotUiState -Status (Get-SetupCopilotIdleStatus) -ClearPlan -Notice '' -LastPlan ([ordered]@{
                id      = [string]$Pending.Token
                status  = 'failed'
                message = $summary
            })
    }
    Publish-SetupWebState -Force
}

function Invoke-SetupWebWizard {
    <#
    .SYNOPSIS
        Browser replacement for Invoke-SetupWizard.
    .DESCRIPTION
        With ApplyAction, renders a step board of clickable cards instead of a menu.
        Every step remains directly reachable when it is available; locked and blocked
        cards explain their prerequisite in a notice. The whole wizard publishes a
        setup overview for assistant context on every screen.
        IsComplete and IsLocked may be
        scriptblocks and are refreshed when step actions change setup state. Completion, input signatures,
        sequential constraints, preview, apply failure recovery, exit confirmation and
        nested return semantics match the console wizard. Without ApplyAction the
        wizard executes steps in order while showing the guided setup trail, and Back
        returns to the previous step.
    .PARAMETER Steps
        Ordered setup step objects using the same properties as the console wizard.
        IsComplete and IsLocked may be scriptblocks evaluated when setup state changes.
        WebMenuAction places a step in the action row above the browser step cards;
        WebMenuActionDisabledReason explains why a disabled action is unavailable.
    .PARAMETER ApplyAction
        Final action after every step completes.
    .PARAMETER RequirePreview
        Requires a successfully completed preview before Apply. Re-running any setup
        step invalidates that preview.
    .PARAMETER ConfirmApplyAction
        Optional callback that must return true to continue with Apply. It runs after
        the readiness checks and immediately before PreApplyAction.
    .PARAMETER ReturnToCaller
        Hides the whole-setup exit action and returns null when the board is cancelled.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Title,
        [Parameter(Mandatory)][array]$Steps,
        [Parameter()][scriptblock]$PreviewAction,
        [Parameter()][string]$PreviewActionName = 'Preview changes',
        [Parameter()][scriptblock]$ApplyAction,
        [Parameter()][string]$ApplyActionName = 'Apply changes',
        [Parameter()][string]$CancelActionName,
        [Parameter()][switch]$RequirePreview,
        [Parameter()][scriptblock]$ConfirmApplyAction,
        [Parameter()][scriptblock]$PreApplyAction,
        [Parameter()][switch]$IsNewRepository,
        [Parameter()][switch]$RequireSequentialSteps,
        [Parameter()][switch]$ReturnToCaller,
        [Parameter()][string]$HelpDocRelativePath,
        [Parameter()][string]$HelpRef
    )

    if ($PreviewAction -and -not $ApplyAction) {
        throw 'PreviewAction requires ApplyAction.'
    }
    if ($RequirePreview -and -not $PreviewAction) {
        throw 'RequirePreview requires PreviewAction.'
    }
    if ($ReturnToCaller -and -not $ApplyAction) {
        throw 'ReturnToCaller requires ApplyAction.'
    }
    if ($Steps.Count -eq 0 -and -not $ApplyAction) {
        return
    }

    $previousCopilotSetupOverview = $script:SetupCopilotSetupOverview
    $stepNames = @($Steps | ForEach-Object { [string]$_.Name })
    $requireSequential = $IsNewRepository -or $RequireSequentialSteps
    $script:SetupWebPrompt = $null
    $script:SetupWebBusy = 'Preparing the setup board...'
    Publish-SetupWebState -Force

    if (-not $ApplyAction) {
        $currentStepIndex = 0
        $completedSteps = [bool[]]::new($Steps.Count)
        $lockedSteps = [bool[]]::new($Steps.Count)
        try {
            while ($currentStepIndex -lt $Steps.Count) {
                $stepProperties = @($Steps[$currentStepIndex].PSObject.Properties.Name)
                $stepHelpDoc = $HelpDocRelativePath
                $stepHelpRef = $HelpRef
                if ($stepProperties -contains 'HelpDocRelativePath' -and -not [string]::IsNullOrWhiteSpace([string]$Steps[$currentStepIndex].HelpDocRelativePath)) {
                    $stepHelpDoc = [string]$Steps[$currentStepIndex].HelpDocRelativePath
                }
                if ($stepProperties -contains 'HelpRef' -and -not [string]::IsNullOrWhiteSpace([string]$Steps[$currentStepIndex].HelpRef)) {
                    $stepHelpRef = [string]$Steps[$currentStepIndex].HelpRef
                }

                $furthestStepIndex = [Math]::Min($currentStepIndex, $Steps.Count - 1)
                $actions = @(
                    [ordered]@{ id = 'continue'; label = 'Continue'; kind = 'primary'; enabled = $true; reason = '' }
                )
                $script:SetupWebWizard = Get-SetupWebWizardView `
                    -Title $Title `
                    -Steps $Steps `
                    -CompletedSteps $completedSteps `
                    -LockedSteps $lockedSteps `
                    -FurthestStepIndex $furthestStepIndex `
                    -CurrentStepIndex $currentStepIndex `
                    -RequireSequentialSteps $true `
                    -Actions $actions
                $script:SetupWebInteractiveVersion = [long]$script:SetupWebInteractiveVersion + 1
                $script:SetupWebPrompt = $null
                $script:SetupWebBusy = "Opening $($stepNames[$currentStepIndex])..."
                Publish-SetupWebState -Force

                Set-SetupWizardContext `
                    -Title $Title `
                    -StepNames $stepNames `
                    -CurrentStepIndex $currentStepIndex `
                    -HelpDocRelativePath $stepHelpDoc `
                    -HelpRef $stepHelpRef
                Set-SetupCopilotWizardOverview `
                    -Title $Title `
                    -Steps $Steps `
                    -CompletedSteps $completedSteps `
                    -LockedSteps $lockedSteps `
                    -FurthestStepIndex $furthestStepIndex `
                    -ActiveStepIndex $currentStepIndex `
                    -RequireSequentialSteps:$requireSequential
                try {
                    & $Steps[$currentStepIndex].Action | Out-Null
                    $completedSteps[$currentStepIndex] = $true
                    $currentStepIndex++
                }
                catch {
                    if (Test-IsSetupWizardBackException -Exception $_.Exception) {
                        if ($currentStepIndex -gt 0) {
                            $completedSteps[$currentStepIndex - 1] = $false
                            $currentStepIndex--
                            continue
                        }

                        throw ([System.OperationCanceledException]::new('Setup cancelled by user.'))
                    }
                    if (Test-IsSetupWizardCancelException -Exception $_.Exception) {
                        return $null
                    }

                    throw
                }
            }
        }
        finally {
            $script:SetupWebWizard = $null
            Clear-SetupWizardContext
            $script:SetupCopilotSetupOverview = $previousCopilotSetupOverview
            Publish-SetupWebState -Force
        }
        return
    }

    $menuStepNames = @($stepNames)
    $previewActionIndex = -1
    if ($PreviewAction) {
        $previewActionIndex = $menuStepNames.Count
        $menuStepNames += $PreviewActionName
    }
    $applyActionIndex = $menuStepNames.Count
    $menuStepNames += $ApplyActionName
    $cancelActionIndex = -1
    if (-not [string]::IsNullOrWhiteSpace($CancelActionName)) {
        $cancelActionIndex = $menuStepNames.Count
        $menuStepNames += $CancelActionName
    }
    $exitActionIndex = -1
    if (-not $ReturnToCaller) {
        $exitActionIndex = $menuStepNames.Count
        $menuStepNames += 'Exit without applying changes'
    }

    # Capture the same initial completion and lock state as the console wizard.
    $lockedSteps = [bool[]]::new($Steps.Count)
    $completedSteps = [bool[]]::new($Steps.Count)
    $completedStepSignatures = [object[]]::new($Steps.Count)
    $previewCompleted = $false
    for ($stepIndex = 0; $stepIndex -lt $Steps.Count; $stepIndex++) {
        $lockedSteps[$stepIndex] = Get-SetupWizardStepBooleanValue -Step $Steps[$stepIndex] -PropertyName 'IsLocked'
        $completedSteps[$stepIndex] = (
            $lockedSteps[$stepIndex] -or
            (Get-SetupWizardStepBooleanValue -Step $Steps[$stepIndex] -PropertyName 'IsComplete')
        )
        if ($completedSteps[$stepIndex]) {
            $completedStepSignatures[$stepIndex] = Get-SetupWizardStepInputSignature -Step $Steps[$stepIndex]
        }
    }

    $furthestStepIndex = -1
    while (($furthestStepIndex + 1) -lt $Steps.Count) {
        $nextIndex = $furthestStepIndex + 1
        $nextProperties = @($Steps[$nextIndex].PSObject.Properties.Name)
        if ($completedSteps[$nextIndex] -or ($nextProperties -contains 'IsOptional' -and [bool]$Steps[$nextIndex].IsOptional)) {
            $furthestStepIndex++
            continue
        }
        break
    }

    $notice = $null
    $noticeTone = 'info'
    $wizardCopilotSessionKey = [guid]::NewGuid().ToString('n')
    $executedWizardCopilotPlanTokens = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    try {
        while ($true) {
            Sync-SetupWizardStepState `
                -Steps $Steps `
                -CompletedSteps $completedSteps `
                -LockedSteps $lockedSteps `
                -CompletedStepSignatures $completedStepSignatures
            $furthestStepIndex = -1
            while (($furthestStepIndex + 1) -lt $Steps.Count) {
                $nextIndex = $furthestStepIndex + 1
                $nextProperties = @($Steps[$nextIndex].PSObject.Properties.Name)
                if ($completedSteps[$nextIndex] -or ($nextProperties -contains 'IsOptional' -and [bool]$Steps[$nextIndex].IsOptional)) {
                    $furthestStepIndex++
                    continue
                }
                break
            }

            $requiredStepIndexes = @(
                for ($requiredIndex = 0; $requiredIndex -lt $Steps.Count; $requiredIndex++) {
                    $requiredProperties = @($Steps[$requiredIndex].PSObject.Properties.Name)
                    if ($requiredProperties -notcontains 'IsOptional' -or -not [bool]$Steps[$requiredIndex].IsOptional) {
                        $requiredIndex
                    }
                }
            )
            $blockingStepNames = @(
                $requiredStepIndexes |
                    Where-Object { -not $completedSteps[$_] } |
                    ForEach-Object { [string]$Steps[$_].Name }
            )
            $allStepsCompleted = $blockingStepNames.Count -eq 0
            $applyReady = $allStepsCompleted -and (-not $RequirePreview -or $previewCompleted)
            $nextStepIndex = -1
            for ($candidateStepIndex = 0; $candidateStepIndex -lt $Steps.Count; $candidateStepIndex++) {
                $candidateProperties = @($Steps[$candidateStepIndex].PSObject.Properties.Name)
                if (-not $completedSteps[$candidateStepIndex] -and
                    ($candidateProperties -notcontains 'IsOptional' -or -not [bool]$Steps[$candidateStepIndex].IsOptional)) {
                    $nextStepIndex = $candidateStepIndex
                    break
                }
            }
            $currentStepIndex = if ($allStepsCompleted) { $applyActionIndex } else { $nextStepIndex }

            $actions = @()
            if ($PreviewAction) {
                $actions += [ordered]@{
                    id      = 'preview'
                    label   = $PreviewActionName
                    kind    = 'secondary'
                    enabled = $allStepsCompleted
                    reason  = $(if ($allStepsCompleted) { '' } else { "Complete $($blockingStepNames -join ', ') before previewing changes." })
                }
            }
            $actions += [ordered]@{
                id      = 'apply'
                label   = $ApplyActionName
                kind    = 'primary'
                enabled = $applyReady
                reason  = $(if ($applyReady) { '' } elseif (-not $allStepsCompleted) { "Complete $($blockingStepNames -join ', ') before applying changes." } else { 'Successfully preview the current selections before applying changes.' })
            }
            if ($cancelActionIndex -ge 0) {
                $actions += [ordered]@{
                    id      = 'cancelAction'
                    label   = $CancelActionName
                    kind    = 'ghost'
                    enabled = $true
                    reason  = ''
                }
            }
            if ($ReturnToCaller) {
                $actions += [ordered]@{
                    id      = 'cancel'
                    label   = 'Back'
                    kind    = 'ghost'
                    enabled = $true
                    reason  = ''
                }
            }
            elseif ($exitActionIndex -ge 0) {
                $actions += [ordered]@{
                    id      = 'exit'
                    label   = 'Exit without applying changes'
                    kind    = 'danger'
                    enabled = $true
                    reason  = ''
                }
            }

            $copilotActions = @()
            $catalog = [System.Collections.Generic.List[object]]::new()
            # The catalogue is ready before opt-in so enabling the assistant or MCP
            # access does not require re-entering the screen to discover actions.
            $stateFingerprint = $wizardCopilotSessionKey + '|' + [bool]$previewCompleted + '|' + [Math]::Max($furthestStepIndex, -1) + '|' + (($completedSteps | ForEach-Object { [bool]$_ }) -join ',') + '|' + (($lockedSteps | ForEach-Object { [bool]$_ }) -join ',')
            foreach ($boardAction in $actions) {
                $boardActionId = [string](Get-OptionalObjectPropertyValue -InputObject $boardAction -PropertyName 'id')
                if (-not [bool](Get-OptionalObjectPropertyValue -InputObject $boardAction -PropertyName 'enabled')) { continue }
                if ($boardActionId -notin @('preview', 'apply')) { continue }
                $label = [string](Get-OptionalObjectPropertyValue -InputObject $boardAction -PropertyName 'label')
                $isApply = $boardActionId -eq 'apply'
                $id = ('setup-' + $boardActionId + '-' + (Get-SetupCopilotActionHash -Value ($stateFingerprint + '|' + $boardActionId)))
                $catalog.Add([pscustomobject]@{
                        Id                   = $id
                        Kind                 = ('setup.' + $boardActionId)
                        Title                = $label
                        Summary              = if ($isApply) { 'Applies the reviewed setup changes using the normal setup flow.' } else { 'Runs the read-only preview of the current setup selections.' }
                        Risk                 = if ($isApply) { 'high' } else { 'normal' }
                        RequiresConfirmation = $isApply
                        Payload              = [ordered]@{ operation = $boardActionId }
                    })
            }
            for ($stepIndex = 0; $stepIndex -lt $Steps.Count; $stepIndex++) {
                $stepProps = @($Steps[$stepIndex].PSObject.Properties.Name)
                $lockedAfterCompletion = ($stepProps -contains 'LockAfterCompletion' -and [bool]$Steps[$stepIndex].LockAfterCompletion -and $completedSteps[$stepIndex])
                if ($lockedSteps[$stepIndex] -or $lockedAfterCompletion) { continue }
                if ($requireSequential -and $stepIndex -gt ($furthestStepIndex + 1)) { continue }
                $stepName = [string]$stepNames[$stepIndex]
                $id = ('setup-step-' + (Get-SetupCopilotActionHash -Value ($stateFingerprint + '|step|' + $stepIndex)))
                $catalog.Add([pscustomobject]@{
                        Id                   = $id
                        Kind                 = 'setup.open-step'
                        Title                = "Open $stepName"
                        Summary              = "Opens the normal setup screen for $stepName. It does not apply changes on its own."
                        Risk                 = 'normal'
                        RequiresConfirmation = $false
                        Payload              = [ordered]@{ operation = 'selectStep'; index = $stepIndex }
                    })
                if ($stepProps -contains 'SubItems') {
                    $subItemsValue = $Steps[$stepIndex].SubItems
                    $subItems = if ($subItemsValue -is [scriptblock]) { @(& $subItemsValue) } elseif ($null -ne $subItemsValue) { @($subItemsValue) } else { @() }
                    $depthStack = [System.Collections.Generic.List[int]]::new()
                    for ($subIndex = 0; $subIndex -lt $subItems.Count; $subIndex++) {
                        $subItem = $subItems[$subIndex]
                        if ($null -eq $subItem) { continue }
                        $subProps = @($subItem.PSObject.Properties.Name)
                        if ($subProps -notcontains 'Label' -or $subProps -notcontains 'Depth' -or $subProps -notcontains 'Target') { continue }
                        $subLabel = [string]$subItem.Label
                        $subDepth = [int]$subItem.Depth
                        if ([string]::IsNullOrWhiteSpace($subLabel) -or $subDepth -lt 1 -or $null -eq $subItem.Target) { continue }
                        if ($subDepth -gt ($depthStack.Count + 1)) { continue }
                        while ($depthStack.Count -ge $subDepth) { $depthStack.RemoveAt($depthStack.Count - 1) }
                        $depthStack.Add($subDepth)
                        $entryId = '{0}:{1}' -f $stepIndex, $subIndex
                        $entryActionId = ('setup-entry-' + (Get-SetupCopilotActionHash -Value ($stateFingerprint + '|entry|' + $stepIndex + '|' + $entryId + '|' + $subLabel)))
                        $catalog.Add([pscustomobject]@{
                                Id                   = $entryActionId
                                Kind                 = 'setup.open-entry'
                                Title                = "Open $stepName`: $subLabel"
                                Summary              = "Opens '$subLabel' in $stepName. It does not apply changes on its own."
                                Risk                 = 'normal'
                                RequiresConfirmation = $false
                                Payload              = [ordered]@{ operation = 'selectEntry'; index = $stepIndex; entryId = $entryId }
                            })
                    }
                }
            }
            $copilotActions = $catalog.ToArray()
            $boardHelpUrl = Get-SetupPromptHelpUrl -DocRelativePath $HelpDocRelativePath -Ref $HelpRef
            $stepHelpItems = @(
                for ($helpIndex = 0; $helpIndex -lt $Steps.Count; $helpIndex++) {
                    $stepHelpProps = @($Steps[$helpIndex].PSObject.Properties.Name)
                    $stepHelpText = ''
                    if ($stepHelpProps -contains 'Help' -and $Steps[$helpIndex].Help) {
                        $stepHelpValue = $Steps[$helpIndex].Help
                        if ($stepHelpValue -is [scriptblock]) { $stepHelpValue = & $stepHelpValue }
                        $stepHelpText = ([string]$stepHelpValue -replace '\s+', ' ').Trim()
                    }
                    [ordered]@{ name = [string]$stepNames[$helpIndex]; help = $stepHelpText; complete = [bool]$completedSteps[$helpIndex] }
                }
            )
            Set-SetupCopilotWizardOverview `
                -Title $Title `
                -Steps $Steps `
                -CompletedSteps $completedSteps `
                -LockedSteps $lockedSteps `
                -FurthestStepIndex $furthestStepIndex `
                -ActiveStepIndex $(if ($currentStepIndex -lt $Steps.Count) { $currentStepIndex } else { -1 }) `
                -RequireSequentialSteps:$requireSequential `
                -PreviewReady:$previewCompleted `
                -CanPreview:([bool]$PreviewAction -and $allStepsCompleted) `
                -CanApply:$applyReady `
                -ReturnToCaller:$ReturnToCaller
            Set-SetupCopilotContext -Surface 'Guided setup' -Context ([ordered]@{
                    title          = $Title
                    steps          = @($stepNames)
                    stepHelp       = @($stepHelpItems)
                    completed      = @($completedSteps)
                    previewReady   = [bool]$previewCompleted
                    availableBoard = @($actions | ForEach-Object { [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'label') })
                    notice         = [string]$notice
                    noticeTone     = [string]$noticeTone
                    helpUrl        = $boardHelpUrl
                    helpHint       = if (-not [string]::IsNullOrWhiteSpace($boardHelpUrl)) { 'Offer this setup guide link (the same page F1 opens in setup) when the user needs more help: ' + $boardHelpUrl } else { '' }
                }) -Actions $copilotActions
            $script:SetupWebWizard = Get-SetupWebWizardView `
                -Title $Title `
                -Steps $Steps `
                -CompletedSteps $completedSteps `
                -LockedSteps $lockedSteps `
                -FurthestStepIndex $furthestStepIndex `
                -CurrentStepIndex $currentStepIndex `
                -RequireSequentialSteps $requireSequential `
                -Actions @($actions) `
                -Notice $notice `
                -NoticeTone $noticeTone
            $script:SetupWebInteractiveVersion = [long]$script:SetupWebInteractiveVersion + 1
            $script:SetupWebPrompt = $null
            $script:SetupWebBusy = $null
            Set-SetupWizardContext `
                -Title $Title `
                -StepNames $menuStepNames `
                -CurrentStepIndex $currentStepIndex `
                -IsNavigationMenu `
                -HelpDocRelativePath $HelpDocRelativePath `
                -HelpRef $HelpRef
            Publish-SetupWebState -Force
            $notice = $null
            $noticeTone = 'info'
            $script:SetupWebWizardNotice = $null

            $action = Read-SetupWebAction
            if ($null -eq $action) {
                if ($ReturnToCaller) {
                    return $null
                }
                throw 'Setup cancelled before changes were applied.'
            }
            $pendingBoardCopilotPlan = $null
            $deferredBoardOutcome = ''

            if ([string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'action') -eq 'copilot' -and
                [string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'operation') -eq 'execute') {
                $deferredCopilotAction = [pscustomobject]@{ Payload = $null }
                try {
                    $completedPlanSteps = @(Invoke-SetupCopilotApprovedPlan `
                            -Plan $action `
                            -Actions $copilotActions `
                            -ExecuteAction {
                                param($payload)
                                if ($null -ne $deferredCopilotAction.Payload) {
                                    throw 'A setup plan can start one board action at a time. Prepare a separate plan for the next action.'
                                }
                                $deferredCopilotAction.Payload = $payload
                            } `
                            -ExecutedPlanTokens $executedWizardCopilotPlanTokens)
                }
                catch {
                    $wizardPlanMessage = 'The approved plan stopped: ' + $_.Exception.Message
                    $notice = $wizardPlanMessage
                    $noticeTone = 'error'
                    Add-SetupCopilotMessage -Role 'assistant' -Text ('The plan stopped. ' + $_.Exception.Message) -Kind 'error'
                    Stop-SetupCopilotAgentRun
                    Set-SetupCopilotUiState -Status (Get-SetupCopilotIdleStatus) -ClearPlan -Notice '' -LastPlan ([ordered]@{ id = [string]$action.planToken; status = 'failed'; message = $_.Exception.Message })
                    Publish-SetupWebState -Force
                    continue
                }
                if ($null -eq $deferredCopilotAction.Payload) {
                    $fileStepTitles = @($completedPlanSteps | ForEach-Object { [string]$_.Title }) -join '; '
                    $agentActive = [bool]$script:SetupCopilotUiState.agentActive
                    if ($agentActive) { Add-SetupCopilotMessage -Role 'assistant' -Text ('Agent action: ' + $fileStepTitles + '.') -Kind 'action' } else { Add-SetupCopilotMessage -Role 'assistant' -Text ('Approved plan step accepted: ' + $fileStepTitles + '.') -Kind 'action' }
                    Set-SetupCopilotUiState -Status (Get-SetupCopilotIdleStatus) -ClearPlan -Notice '' -LastPlan ([ordered]@{ id = [string]$action.planToken; status = 'completed'; message = $fileStepTitles })
                    if ($agentActive) { Set-SetupCopilotAgentContinuationReady }
                    Publish-SetupWebState -Force
                    continue
                }
                $stepTitles = @($completedPlanSteps | ForEach-Object { [string]$_.Title }) -join '; '
                $pendingBoardCopilotPlan = [pscustomobject]@{
                    Token   = [string]$action.planToken
                    Summary = $stepTitles
                }
                $action = [pscustomobject]@{
                    action    = 'wizard'
                    operation = [string]$deferredCopilotAction.Payload.operation
                    index     = [int](Get-OptionalObjectPropertyValue -InputObject $deferredCopilotAction.Payload -PropertyName 'index')
                    entryId   = [string](Get-OptionalObjectPropertyValue -InputObject $deferredCopilotAction.Payload -PropertyName 'entryId')
                }
            }
            if ([string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'action') -ne 'wizard') {
                continue
            }
            $operation = [string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'operation')

            switch ($operation) {
                'selectStep' {
                    $selectedStepIndex = -1
                    $stepValue = Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'index'
                    if (-not [int]::TryParse([string]$stepValue, [ref]$selectedStepIndex) -or
                        $selectedStepIndex -lt 0 -or $selectedStepIndex -ge $Steps.Count) {
                        $notice = 'Choose a setup step card to continue.'
                        break
                    }

                    $selectedStepProperties = @($Steps[$selectedStepIndex].PSObject.Properties.Name)
                    $selectedUnavailableReason = Get-SetupWizardStepUnavailableReason -Step $Steps[$selectedStepIndex]
                    if (-not [string]::IsNullOrWhiteSpace($selectedUnavailableReason)) {
                        $notice = $selectedUnavailableReason
                        $noticeTone = 'info'
                        break
                    }
                    $lockedAfterCompletion = (
                        $selectedStepProperties -contains 'LockAfterCompletion' -and
                        [bool]$Steps[$selectedStepIndex].LockAfterCompletion -and
                        $completedSteps[$selectedStepIndex]
                    )
                    if ($lockedSteps[$selectedStepIndex] -or $lockedAfterCompletion) {
                        $notice = 'This setup step is locked because it has already been completed.'
                        break
                    }
                    if ($requireSequential -and $selectedStepIndex -gt ($furthestStepIndex + 1)) {
                        $notice = 'Complete the earlier setup steps before moving forward.'
                        break
                    }

                    $stepHelpDoc = $HelpDocRelativePath
                    $stepHelpRef = $HelpRef
                    if ($selectedStepProperties -contains 'HelpDocRelativePath' -and -not [string]::IsNullOrWhiteSpace([string]$Steps[$selectedStepIndex].HelpDocRelativePath)) {
                        $stepHelpDoc = [string]$Steps[$selectedStepIndex].HelpDocRelativePath
                    }
                    if ($selectedStepProperties -contains 'HelpRef' -and -not [string]::IsNullOrWhiteSpace([string]$Steps[$selectedStepIndex].HelpRef)) {
                        $stepHelpRef = [string]$Steps[$selectedStepIndex].HelpRef
                    }

                    Set-SetupWizardContext `
                        -Title $Title `
                        -StepNames $menuStepNames `
                        -CurrentStepIndex $selectedStepIndex `
                        -HelpDocRelativePath $stepHelpDoc `
                        -HelpRef $stepHelpRef
                    Set-SetupCopilotWizardOverview `
                        -Title $Title `
                        -Steps $Steps `
                        -CompletedSteps $completedSteps `
                        -LockedSteps $lockedSteps `
                        -FurthestStepIndex $furthestStepIndex `
                        -ActiveStepIndex $selectedStepIndex `
                        -RequireSequentialSteps:$requireSequential `
                        -PreviewReady:$false `
                        -CanPreview:$false `
                        -CanApply:$false `
                        -ReturnToCaller:$ReturnToCaller
                    $script:SetupWebPrompt = $null
                    $script:SetupWebBusy = "Opening $($stepNames[$selectedStepIndex])..."
                    Publish-SetupWebState -Force
                    try {
                        $previewCompleted = $false
                        & $Steps[$selectedStepIndex].Action | Out-Null
                    }
                    catch {
                        if (Test-IsSetupWizardBackException -Exception $_.Exception) {
                            Complete-SetupWebCopilotDeferredPlan -Pending $pendingBoardCopilotPlan -Status 'failed' -Message 'The operator backed out of the setup step.'
                            $deferredBoardOutcome = 'failed'
                            continue
                        }
                        if (Test-IsSetupWizardCancelException -Exception $_.Exception) {
                            Complete-SetupWebCopilotDeferredPlan -Pending $pendingBoardCopilotPlan -Status 'failed' -Message 'The operator cancelled setup.'
                            $deferredBoardOutcome = 'failed'
                            return $null
                        }
                        if ($_.Exception -is [System.OperationCanceledException] -or (Test-IsUserInterruptException -Exception $_.Exception)) {
                            Complete-SetupWebCopilotDeferredPlan -Pending $pendingBoardCopilotPlan -Status 'failed' -Message $_.Exception.Message
                            $deferredBoardOutcome = 'failed'
                            throw
                        }
                        Write-SetupWebWizardFailure -Context "Error in $($stepNames[$selectedStepIndex])" -ErrorRecord $_
                        $notice = [string](Get-Variable -Name 'SetupWebWizardNotice' -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
                        $noticeTone = 'error'
                        Complete-SetupWebCopilotDeferredPlan -Pending $pendingBoardCopilotPlan -Status 'failed' -Message $(if ([string]::IsNullOrWhiteSpace($notice)) { $_.Exception.Message } else { $notice })
                        $deferredBoardOutcome = 'failed'
                        continue
                    }

                    $script:SetupWebPrompt = $null
                    $script:SetupWebBusy = 'Updating setup steps...'
                    Publish-SetupWebState -Force
                    $completedSteps[$selectedStepIndex] = $true
                    $completedStepSignatures[$selectedStepIndex] = Get-SetupWizardStepInputSignature -Step $Steps[$selectedStepIndex]
                    Sync-SetupWizardStepState `
                        -Steps $Steps `
                        -CompletedSteps $completedSteps `
                        -LockedSteps $lockedSteps `
                        -CompletedStepSignatures $completedStepSignatures
                    for ($laterStepIndex = $selectedStepIndex + 1; $laterStepIndex -lt $Steps.Count; $laterStepIndex++) {
                        if ($lockedSteps[$laterStepIndex]) {
                            continue
                        }

                        $laterStepProperties = @($Steps[$laterStepIndex].PSObject.Properties.Name)
                        if ($laterStepProperties -contains 'IsOptional' -and [bool]$Steps[$laterStepIndex].IsOptional) {
                            continue
                        }
                        if ($laterStepProperties -contains 'InputSignature' -and $completedSteps[$laterStepIndex]) {
                            $currentSignature = Get-SetupWizardStepInputSignature -Step $Steps[$laterStepIndex]
                            if ($currentSignature -ceq [string]$completedStepSignatures[$laterStepIndex]) {
                                continue
                            }
                        }

                        $completedSteps[$laterStepIndex] = $false
                        $completedStepSignatures[$laterStepIndex] = $null
                    }

                    $furthestStepIndex = -1
                    while (($furthestStepIndex + 1) -lt $Steps.Count) {
                        $nextIndex = $furthestStepIndex + 1
                        $nextProperties = @($Steps[$nextIndex].PSObject.Properties.Name)
                        if ($completedSteps[$nextIndex] -or ($nextProperties -contains 'IsOptional' -and [bool]$Steps[$nextIndex].IsOptional)) {
                            $furthestStepIndex++
                            continue
                        }
                        break
                    }
                    Complete-SetupWebCopilotDeferredPlan -Pending $pendingBoardCopilotPlan -Status 'completed'
                    $deferredBoardOutcome = 'completed'
                }
                'selectEntry' {
                    $entryId = [string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'entryId')
                    $targets = Get-Variable -Name 'SetupWebWizardSubItemTargets' -Scope Script -ValueOnly -ErrorAction SilentlyContinue
                    if ([string]::IsNullOrWhiteSpace($entryId) -or $null -eq $targets -or -not $targets.ContainsKey($entryId)) {
                        $notice = 'That branch or environment is no longer available.'
                        break
                    }

                    $selectedStepIndex = -1
                    $stepValue = Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'index'
                    if (-not [int]::TryParse([string]$stepValue, [ref]$selectedStepIndex) -or
                        $selectedStepIndex -lt 0 -or $selectedStepIndex -ge $Steps.Count) {
                        $notice = 'Choose a setup step card to continue.'
                        break
                    }
                    $selectedUnavailableReason = Get-SetupWizardStepUnavailableReason -Step $Steps[$selectedStepIndex]
                    if (-not [string]::IsNullOrWhiteSpace($selectedUnavailableReason)) {
                        $notice = $selectedUnavailableReason
                        $noticeTone = 'info'
                        break
                    }
                    if ($requireSequential -and $selectedStepIndex -gt ($furthestStepIndex + 1)) {
                        $notice = 'Complete the earlier setup steps before moving forward.'
                        break
                    }

                    $selectedStepProperties = @($Steps[$selectedStepIndex].PSObject.Properties.Name)
                    $stepHelpDoc = $HelpDocRelativePath
                    $stepHelpRef = $HelpRef
                    if ($selectedStepProperties -contains 'HelpDocRelativePath' -and -not [string]::IsNullOrWhiteSpace([string]$Steps[$selectedStepIndex].HelpDocRelativePath)) {
                        $stepHelpDoc = [string]$Steps[$selectedStepIndex].HelpDocRelativePath
                    }
                    if ($selectedStepProperties -contains 'HelpRef' -and -not [string]::IsNullOrWhiteSpace([string]$Steps[$selectedStepIndex].HelpRef)) {
                        $stepHelpRef = [string]$Steps[$selectedStepIndex].HelpRef
                    }

                    Set-SetupWizardContext `
                        -Title $Title `
                        -StepNames $menuStepNames `
                        -CurrentStepIndex $selectedStepIndex `
                        -HelpDocRelativePath $stepHelpDoc `
                        -HelpRef $stepHelpRef
                    Set-SetupCopilotWizardOverview `
                        -Title $Title `
                        -Steps $Steps `
                        -CompletedSteps $completedSteps `
                        -LockedSteps $lockedSteps `
                        -FurthestStepIndex $furthestStepIndex `
                        -ActiveStepIndex $selectedStepIndex `
                        -RequireSequentialSteps:$requireSequential `
                        -PreviewReady:$false `
                        -CanPreview:$false `
                        -CanApply:$false `
                        -ReturnToCaller:$ReturnToCaller
                    $script:SetupWebPrompt = $null
                    $script:SetupWebBusy = "Opening $($stepNames[$selectedStepIndex])..."
                    Publish-SetupWebState -Force
                    try {
                        $previewCompleted = $false
                        & $Steps[$selectedStepIndex].Action $targets[$entryId] | Out-Null
                    }
                    catch {
                        if (Test-IsSetupWizardBackException -Exception $_.Exception) {
                            Complete-SetupWebCopilotDeferredPlan -Pending $pendingBoardCopilotPlan -Status 'failed' -Message 'The operator backed out of the setup entry.'
                            $deferredBoardOutcome = 'failed'
                            continue
                        }
                        if (Test-IsSetupWizardCancelException -Exception $_.Exception) {
                            Complete-SetupWebCopilotDeferredPlan -Pending $pendingBoardCopilotPlan -Status 'failed' -Message 'The operator cancelled setup.'
                            $deferredBoardOutcome = 'failed'
                            return $null
                        }
                        if ($_.Exception -is [System.OperationCanceledException] -or (Test-IsUserInterruptException -Exception $_.Exception)) {
                            Complete-SetupWebCopilotDeferredPlan -Pending $pendingBoardCopilotPlan -Status 'failed' -Message $_.Exception.Message
                            $deferredBoardOutcome = 'failed'
                            throw
                        }
                        Write-SetupWebWizardFailure -Context "Error in $($stepNames[$selectedStepIndex])" -ErrorRecord $_
                        $notice = [string](Get-Variable -Name 'SetupWebWizardNotice' -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
                        $noticeTone = 'error'
                        Complete-SetupWebCopilotDeferredPlan -Pending $pendingBoardCopilotPlan -Status 'failed' -Message $(if ([string]::IsNullOrWhiteSpace($notice)) { $_.Exception.Message } else { $notice })
                        $deferredBoardOutcome = 'failed'
                        continue
                    }

                    $script:SetupWebPrompt = $null
                    $script:SetupWebBusy = 'Updating setup steps...'
                    Publish-SetupWebState -Force
                    $completedSteps[$selectedStepIndex] = $true
                    $completedStepSignatures[$selectedStepIndex] = Get-SetupWizardStepInputSignature -Step $Steps[$selectedStepIndex]
                    Sync-SetupWizardStepState `
                        -Steps $Steps `
                        -CompletedSteps $completedSteps `
                        -LockedSteps $lockedSteps `
                        -CompletedStepSignatures $completedStepSignatures
                    for ($laterStepIndex = $selectedStepIndex + 1; $laterStepIndex -lt $Steps.Count; $laterStepIndex++) {
                        if ($lockedSteps[$laterStepIndex]) {
                            continue
                        }

                        $laterStepProperties = @($Steps[$laterStepIndex].PSObject.Properties.Name)
                        if ($laterStepProperties -contains 'IsOptional' -and [bool]$Steps[$laterStepIndex].IsOptional) {
                            continue
                        }
                        if ($laterStepProperties -contains 'InputSignature' -and $completedSteps[$laterStepIndex]) {
                            $currentSignature = Get-SetupWizardStepInputSignature -Step $Steps[$laterStepIndex]
                            if ($currentSignature -ceq [string]$completedStepSignatures[$laterStepIndex]) {
                                continue
                            }
                        }

                        $completedSteps[$laterStepIndex] = $false
                        $completedStepSignatures[$laterStepIndex] = $null
                    }

                    $furthestStepIndex = -1
                    while (($furthestStepIndex + 1) -lt $Steps.Count) {
                        $nextIndex = $furthestStepIndex + 1
                        $nextProperties = @($Steps[$nextIndex].PSObject.Properties.Name)
                        if ($completedSteps[$nextIndex] -or ($nextProperties -contains 'IsOptional' -and [bool]$Steps[$nextIndex].IsOptional)) {
                            $furthestStepIndex++
                            continue
                        }
                        break
                    }
                    Complete-SetupWebCopilotDeferredPlan -Pending $pendingBoardCopilotPlan -Status 'completed'
                    $deferredBoardOutcome = 'completed'
                }
                'preview' {
                    if (-not $allStepsCompleted) {
                        $notice = 'Complete every setup step before previewing changes.'
                        break
                    }

                    Set-SetupWizardContext `
                        -Title $Title `
                        -StepNames $menuStepNames `
                        -CurrentStepIndex $previewActionIndex `
                        -HelpDocRelativePath $HelpDocRelativePath `
                        -HelpRef $HelpRef
                    $script:SetupWebPrompt = $null
                    try {
                        $script:SetupWebBusy = 'Preparing the change preview...'
                        Publish-SetupWebState -Force
                        $previewResult = & $PreviewAction
                        if ($previewResult -is [bool] -and -not $previewResult) {
                            $previewCompleted = $false
                            $notice = 'The preview did not complete successfully. Resolve the reported issue and preview again.'
                            $noticeTone = 'error'
                            Complete-SetupWebCopilotDeferredPlan -Pending $pendingBoardCopilotPlan -Status 'failed' -Message $notice
                            $deferredBoardOutcome = 'failed'
                        }
                        else {
                            $previewCompleted = $true
                            $notice = 'Preview completed. Apply is available for the reviewed selections.'
                            $noticeTone = 'info'
                            Complete-SetupWebCopilotDeferredPlan -Pending $pendingBoardCopilotPlan -Status 'completed'
                            $deferredBoardOutcome = 'completed'
                        }
                    }
                    catch {
                        if (Test-IsSetupWizardBackException -Exception $_.Exception) {
                            Complete-SetupWebCopilotDeferredPlan -Pending $pendingBoardCopilotPlan -Status 'failed' -Message 'The operator backed out of preview.'
                            $deferredBoardOutcome = 'failed'
                            continue
                        }
                        if ($_.Exception -is [System.OperationCanceledException] -or (Test-IsUserInterruptException -Exception $_.Exception)) {
                            Complete-SetupWebCopilotDeferredPlan -Pending $pendingBoardCopilotPlan -Status 'failed' -Message $_.Exception.Message
                            $deferredBoardOutcome = 'failed'
                            throw
                        }
                        Write-SetupWebWizardFailure -Context "Preview failed" -ErrorRecord $_
                        $notice = [string](Get-Variable -Name 'SetupWebWizardNotice' -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
                        $noticeTone = 'error'
                        Complete-SetupWebCopilotDeferredPlan -Pending $pendingBoardCopilotPlan -Status 'failed' -Message $(if ([string]::IsNullOrWhiteSpace($notice)) { $_.Exception.Message } else { $notice })
                        $deferredBoardOutcome = 'failed'
                        continue
                    }
                }
                'apply' {
                    if (-not $allStepsCompleted) {
                        $notice = 'Complete every setup step before applying changes.'
                        break
                    }
                    if ($RequirePreview -and -not $previewCompleted) {
                        $notice = 'Successfully preview the current selections before applying changes.'
                        break
                    }

                    Set-SetupWizardContext `
                        -Title $Title `
                        -StepNames $menuStepNames `
                        -CurrentStepIndex $applyActionIndex `
                        -HelpDocRelativePath $HelpDocRelativePath `
                        -HelpRef $HelpRef
                    $script:SetupWebPrompt = $null
                    $applyAttempted = $false
                    try {
                        if ($ConfirmApplyAction -and -not (& $ConfirmApplyAction)) {
                            $notice = 'Apply was cancelled. Review the plan before applying changes.'
                            $noticeTone = 'info'
                            Complete-SetupWebCopilotDeferredPlan -Pending $pendingBoardCopilotPlan -Status 'failed' -Message $notice
                            $deferredBoardOutcome = 'failed'
                            break
                        }
                        $script:SetupWebBusy = "Applying $ApplyActionName..."
                        Publish-SetupWebState -Force
                        $applyAttempted = $true
                        if ($PreApplyAction) {
                            & $PreApplyAction
                        }
                        $applyResult = & $ApplyAction
                        Set-SetupReviewOutcomeState -State 'Succeeded'
                        Complete-SetupWebCopilotDeferredPlan -Pending $pendingBoardCopilotPlan -Status 'completed'
                        $deferredBoardOutcome = 'completed'
                        return $applyResult
                    }
                    catch {
                        if (Test-IsSetupWizardBackException -Exception $_.Exception) {
                            Complete-SetupWebCopilotDeferredPlan -Pending $pendingBoardCopilotPlan -Status 'failed' -Message 'The operator backed out of apply.'
                            $deferredBoardOutcome = 'failed'
                            continue
                        }
                        if (Test-IsUserInterruptException -Exception $_.Exception) {
                            if ($applyAttempted) {
                                Set-SetupReviewOutcomeState -State 'Failed' -FailureMessage $_.Exception.Message
                            }
                            Complete-SetupWebCopilotDeferredPlan -Pending $pendingBoardCopilotPlan -Status 'failed' -Message $_.Exception.Message
                            $deferredBoardOutcome = 'failed'
                            throw
                        }

                        if ($applyAttempted) {
                            Set-SetupReviewOutcomeState -State 'Failed' -FailureMessage $_.Exception.Message
                        }
                        Write-SetupWebWizardApplyFailure -OperationName $ApplyActionName -ErrorRecord $_
                        $notice = [string](Get-Variable -Name 'SetupWebWizardNotice' -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
                        $noticeTone = 'error'
                        Complete-SetupWebCopilotDeferredPlan -Pending $pendingBoardCopilotPlan -Status 'failed' -Message $(if ([string]::IsNullOrWhiteSpace($notice)) { $_.Exception.Message } else { $notice })
                        $deferredBoardOutcome = 'failed'
                        continue
                    }
                }
                'cancelAction' {
                    return $null
                }
                'cancel' {
                    if ($ReturnToCaller) {
                        return $null
                    }
                    throw 'Setup cancelled before changes were applied.'
                }
                'exit' {
                    Set-SetupWizardContext `
                        -Title $Title `
                        -StepNames $menuStepNames `
                        -CurrentStepIndex $exitActionIndex `
                        -HelpDocRelativePath $HelpDocRelativePath `
                        -HelpRef $HelpRef
                    try {
                        $exitWithoutApplying = Read-SetupWebYesNo `
                            -Prompt 'Exit setup without applying changes?' `
                            -PromptGuidanceLines @(
                                'Your current setup selections will not be applied.',
                                'Resources created during earlier setup prerequisites are not rolled back.'
                            ) `
                            -DefaultNo `
                            -OperatorConfirmation
                    }
                    catch {
                        if (Test-IsSetupWizardBackException -Exception $_.Exception) {
                            continue
                        }
                        throw
                    }

                    if ($exitWithoutApplying) {
                        throw 'Setup exited without applying changes.'
                    }
                }
                default {
                    $notice = 'Choose a setup step or action card to continue.'
                }
            }
            if ($null -ne $pendingBoardCopilotPlan -and [string]::IsNullOrEmpty($deferredBoardOutcome)) {
                $failedBoardMessage = if (-not [string]::IsNullOrWhiteSpace($notice)) { [string]$notice } else { 'The approved board action did not complete.' }
                Complete-SetupWebCopilotDeferredPlan -Pending $pendingBoardCopilotPlan -Status 'failed' -Message $failedBoardMessage
            }
        }
    }
    finally {
        $script:SetupWebWizard = $null
        Clear-SetupWizardContext
        $script:SetupCopilotSetupOverview = $previousCopilotSetupOverview
        Publish-SetupWebState -Force
    }
}

function Show-SetupWebFileChangeSummary {
    # Captures the repository file status list for the browser review screen.
    [CmdletBinding()]
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$FileChanges = @()
    )

    $files = @(
        foreach ($change in @($FileChanges | Sort-Object Path -CaseSensitive)) {
            [ordered]@{
                path   = [string]$change.Path
                status = [string]$change.Status
            }
        }
    )

    Add-SetupWebContentBlock -Block ([ordered]@{
            type    = 'files'
            heading = 'Repository files'
            files   = $files
        })
}

function Show-SetupWebResourceChangeSummary {
    # Captures the deferred external-resource plan; secrets must never be included.
    [CmdletBinding()]
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$ResourceChanges = @(),
        [Parameter()][string]$Note = 'Resources already provisioned earlier to support setup are excluded.'
    )

    $items = @()
    for ($index = 0; $index -lt $ResourceChanges.Count; $index++) {
        $change = $ResourceChanges[$index]
        foreach ($propertyName in @('Action', 'Resource', 'Target')) {
            if ($change.PSObject.Properties.Name -notcontains $propertyName -or [string]::IsNullOrWhiteSpace([string]$change.$propertyName)) {
                throw "Resource change at index $index is missing required '$propertyName' text."
            }
        }

        $items += [ordered]@{
            action  = [string]$change.Action
            resource = [string]$change.Resource
            target  = [string]$change.Target
            details = [string](Get-OptionalObjectPropertyValue -InputObject $change -PropertyName 'Details')
        }
    }

    Add-SetupWebContentBlock -Block ([ordered]@{
            type    = 'resources'
            heading = 'Deferred external resource changes'
            items   = $items
            note    = $Note
        })
}

function Show-SetupWebSideBySideDiff {
    <#
    .SYNOPSIS
        Renders a before/after file comparison in the browser.
    .DESCRIPTION
        Displays one file and waits for the close action. Rows use the same pairing
        helper as the console viewer. Runs of more than twelve unchanged lines are
        collapsed by default and can be expanded. NoPaging is accepted for caller
        compatibility; the browser scrolls instead of paging.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'NoPaging', Justification = 'Compatibility parameter retained; the browser viewer always shows the complete file.')]
    [CmdletBinding()]
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$FileChanges = @(),
        [Parameter()][string]$Title = 'Repository file changes',
        [Parameter()][AllowNull()][object]$PublicationTarget,
        [Parameter()][switch]$NoPaging
    )

    if ($FileChanges.Count -gt 1) {
        throw 'The side-by-side diff viewer displays one file at a time.'
    }
    if ($FileChanges.Count -eq 0) {
        Add-SetupWebActivity -Text 'No file changes to display.' -Tone 'muted'
        return
    }

    $change = $FileChanges[0]
    $diffRows = @(Get-SetupSideBySideDiffRow -BeforeContent $change.BeforeContent -AfterContent $change.AfterContent)
    $hasTextChanges = @($diffRows | Where-Object { $_.Type -ne 'Context' }).Count -gt 0
    if (-not $hasTextChanges) {
        $noticeText = if ($change.Status -eq 'Modified') {
            'Text is unchanged; only file encoding or line endings differ.'
        }
        else {
            '(empty file)'
        }
        $diffRows = @([pscustomobject]@{
                Type      = 'Notice'
                LeftText  = if ($change.Status -eq 'Deleted') { $noticeText } else { '' }
                RightText = if ($change.Status -eq 'Deleted') { '' } else { $noticeText }
            })
    }

    $rows = [System.Collections.Generic.List[object]]::new()
    $contextRows = [System.Collections.Generic.List[object]]::new()
    $appendContextRows = {
        param(
            [System.Collections.Generic.List[object]]$DisplayRows,
            [System.Collections.Generic.List[object]]$PendingRows
        )

        if ($PendingRows.Count -eq 0) {
            return
        }

        $normalizedRows = @(
            foreach ($contextRow in $PendingRows) {
                [ordered]@{
                    type  = [string]$contextRow.Type
                    left  = [string]$contextRow.LeftText
                    right = [string]$contextRow.RightText
                }
            }
        )
        if ($PendingRows.Count -gt 12) {
            $DisplayRows.Add([ordered]@{
                    type        = 'CollapsedContext'
                    count       = $PendingRows.Count
                    contextRows = $normalizedRows
                })
        }
        else {
            foreach ($normalizedRow in $normalizedRows) {
                $DisplayRows.Add($normalizedRow)
            }
        }
        $PendingRows.Clear()
    }

    foreach ($diffRow in $diffRows) {
        if ($diffRow.Type -eq 'Context') {
            $contextRows.Add($diffRow)
            continue
        }

        & $appendContextRows $rows $contextRows
        $rows.Add([ordered]@{
                type  = [string]$diffRow.Type
                left  = [string]$diffRow.LeftText
                right = [string]$diffRow.RightText
            })
    }
    & $appendContextRows $rows $contextRows

    $prompt = Get-SetupWebPromptBase -Kind 'diff' -Title $Title
    $branchName = [string](Get-OptionalObjectPropertyValue -InputObject $PublicationTarget -PropertyName 'TargetBranch')
    if (
        $PublicationTarget -and
        [string](Get-OptionalObjectPropertyValue -InputObject $PublicationTarget -PropertyName 'Mode') -eq 'PullRequest' -and
        -not [string]::IsNullOrWhiteSpace([string](Get-OptionalObjectPropertyValue -InputObject $PublicationTarget -PropertyName 'SourceBranch'))
    ) {
        $branchName = [string]$PublicationTarget.SourceBranch
    }
    $prompt['file'] = [ordered]@{
        path          = [string]$change.Path
        status        = [string]$change.Status
        repository    = [string](Get-OptionalObjectPropertyValue -InputObject $PublicationTarget -PropertyName 'RepositoryName')
        repositoryUrl = [string](Get-OptionalObjectPropertyValue -InputObject $PublicationTarget -PropertyName 'RepositoryUrl')
        branch        = $branchName
    }
    $prompt['rows'] = $rows.ToArray()
    $prompt['summary'] = if ($hasTextChanges) {
        "$(@($diffRows | Where-Object { $_.Type -in @('Added', 'Modified') }).Count) added or changed line(s), $(@($diffRows | Where-Object { $_.Type -in @('Deleted', 'Modified') }).Count) removed or changed line(s)."
    }
    else {
        ''
    }
    $promptId = Publish-SetupWebPrompt -Prompt $prompt

    while ($true) {
        $action = Read-SetupWebPromptAction -PromptId $promptId
        switch ([string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'action')) {
            'diff' { Complete-SetupWebPrompt; return }
            'back' { Complete-SetupWebPrompt; return }
            'cancel' { Invoke-SetupWebCancelNavigation }
        }
    }
}

function Show-SetupWebReviewActionDetails {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Displays the details of one review action in the browser.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object]$ActionItem
    )

    $prompt = Get-SetupWebPromptBase -Kind 'reviewItem' -Title ([string]$ActionItem.ParentName)
    $prompt['titleIcon'] = [string]$ActionItem.ParentIcon
    $prompt['message'] = [string]$ActionItem.Summary
    $prompt['item'] = [ordered]@{
        action   = [string]$ActionItem.Action
        resource = [string]$ActionItem.Resource
        type     = [string]$ActionItem.Type
        icon     = [string]$ActionItem.Icon
        displayName = [string]$ActionItem.DisplayName
        groupName = [string]$ActionItem.GroupName
        groupIcon = [string]$ActionItem.GroupIcon
        target   = [string]$ActionItem.Target
        operationName = [string]$ActionItem.OperationName
        summary  = [string]$ActionItem.Summary
        details  = [string]$ActionItem.Details
        links    = @(
            foreach ($link in @($ActionItem.Links)) {
                [ordered]@{
                    label = [string]$link.Label
                    url   = [string]$link.Url
                }
            }
        )
    }
    $promptId = Publish-SetupWebPrompt -Prompt $prompt

    while ($true) {
        $action = Read-SetupWebPromptAction -PromptId $promptId
        switch ([string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'action')) {
            'reviewItem' { Complete-SetupWebPrompt; return }
            'back' { Complete-SetupWebPrompt; return }
            'cancel' { Invoke-SetupWebCancelNavigation }
        }
    }
}

function ConvertTo-SetupWebReviewActionItems {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Converts all review actions to browser payload items.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][object]$ActionPlan
    )

    return @(
        foreach ($item in $ActionPlan.Items) {
            [ordered]@{
                kind     = [string]$item.Kind
                action   = [string]$item.Action
                resource = [string]$item.Resource
                type     = [string]$item.Type
                icon     = [string]$item.Icon
                displayName = [string]$item.DisplayName
                parentName = [string]$item.ParentName
                parentIcon = [string]$item.ParentIcon
                operationName = [string]$item.OperationName
                groupName = [string]$item.GroupName
                groupIcon = [string]$item.GroupIcon
                target   = [string]$item.Target
                label    = [string]$item.Label
                summary  = [string]$item.Summary
                details  = [string]$item.Details
                status   = if ($item.FileChange) { [string]$item.FileChange.Status } else { '' }
                links    = @(
                    foreach ($link in @($item.Links)) {
                        [ordered]@{
                            label = [string]$link.Label
                            url   = [string]$link.Url
                        }
                    }
                )
            }
        }
    )
}

function Read-SetupWebApplyConfirmation {
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$Prompt,
        [Parameter(Mandatory)][object]$ActionPlan,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Context,
        [Parameter()][AllowEmptyCollection()][string[]]$PlanNotes = @(),
        [Parameter()][AllowEmptyCollection()][string[]]$Warnings = @()
    )

    $contextValues = @(
        foreach ($key in $Context.Keys) {
            [ordered]@{
                label = [string]$key
                value = [string]$Context[$key]
            }
        }
    )
    $contextBlock = [ordered]@{
        type    = 'keyvalue'
        heading = 'Setup target'
        values  = $contextValues
    }
    $reviewItems = @(ConvertTo-SetupWebReviewActionItems -ActionPlan $ActionPlan)
    $navigation = Get-SetupWebPromptNavigation

    while ($true) {
        $promptEnvelope = Get-SetupWebPromptBase `
            -Kind 'review' `
            -Title $Prompt `
            -Blocks @($contextBlock) `
            -AllowBack:$navigation.AllowBack `
            -CancelLabel $navigation.CancelLabel
        $promptEnvelope['actions'] = $reviewItems
        $promptEnvelope['actionCount'] = $ActionPlan.ActionCount
        $promptEnvelope['optionalActionCount'] = $ActionPlan.OptionalActionCount
        $promptEnvelope['reviewOnlyCount'] = $ActionPlan.ReviewOnlyCount
        $promptEnvelope['planNote'] = 'This is the same action plan shown in Preview. Select any action to inspect its details.'
        $promptEnvelope['planNotes'] = @($PlanNotes)
        $promptEnvelope['warnings'] = @($Warnings)
        $promptEnvelope['confirmation'] = $true
        $promptId = Publish-SetupWebPrompt -Prompt $promptEnvelope

        $republish = $false
        while ($true) {
            $action = Read-SetupWebPromptAction -PromptId $promptId
            switch ([string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'action')) {
                'review' {
                    $operation = [string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'operation')
                    if ($operation -eq 'openItem') {
                        $selectedIndex = -1
                        $itemValue = Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'index'
                        if ([int]::TryParse([string]$itemValue, [ref]$selectedIndex) -and
                            $selectedIndex -ge 0 -and $selectedIndex -lt $ActionPlan.Items.Count) {
                            $selectedItem = $ActionPlan.Items[$selectedIndex]
                            if ($selectedItem.Kind -eq 'File') {
                                Show-SetupWebSideBySideDiff `
                                    -Title 'Repository file changes' `
                                    -FileChanges @($selectedItem.FileChange) `
                                    -PublicationTarget $ActionPlan.PublicationTarget
                            }
                            else {
                                Show-SetupWebReviewActionDetails -ActionItem $selectedItem
                            }
                            $republish = $true
                            break
                        }
                    }
                }
                'yes' {
                    Complete-SetupWebPrompt
                    return $true
                }
                'no' {
                    Complete-SetupWebPrompt
                    return $false
                }
                'back' { Invoke-SetupWebBackNavigation }
                'cancel' { Invoke-SetupWebCancelNavigation }
            }
            if ($republish) {
                break
            }
        }
    }
}

function Show-SetupWebChangeReview {
    <#
    .SYNOPSIS
        Browser replacement for Show-SetupChangeReview.
    .DESCRIPTION
        Captures setup summary tables and renders one selectable action list for
        provider-resource and repository-file changes.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$FileChanges = @(),
        [Parameter()][AllowEmptyCollection()][object[]]$ResourceChanges = @(),
        [Parameter()][string]$ResourceChangeNote = 'The list shows only changes that remain to be made.',
        [Parameter()][AllowNull()][object]$PublicationTarget,
        [Parameter(Mandatory)][scriptblock]$SummaryAction,
        [Parameter()][switch]$PreviewOnly,
        [Parameter()][switch]$SkipReview
    )

    $capture = [System.Collections.Generic.List[object]]::new()
    $previousCapture = Get-Variable -Name 'SetupWebCaptureBlocks' -Scope Script -ValueOnly -ErrorAction SilentlyContinue
    $script:SetupWebCaptureBlocks = $capture
    try {
        & $SummaryAction
    }
    finally {
        $script:SetupWebCaptureBlocks = $previousCapture
    }

    $actionPlan = Get-SetupReviewActionPlan `
        -FileChanges $FileChanges `
        -ResourceChanges $ResourceChanges `
        -PublicationTarget $PublicationTarget
    Set-SetupReviewOutcomePlan -ActionPlan $actionPlan
    $reviewItems = @(ConvertTo-SetupWebReviewActionItems -ActionPlan $actionPlan)

    if ($SkipReview) {
        $actionUnit = if ($actionPlan.ActionCount -eq 1) { 'action' } else { 'actions' }
        Add-SetupWebActivity -Text "Review prepared with $($actionPlan.ActionCount) $actionUnit and $($actionPlan.OptionalActionCount) optional." -Tone 'info'
        foreach ($item in $actionPlan.Items) {
            Add-SetupWebActivity -Text "$($item.GroupName) > $($item.ParentName) > $($item.OperationName): $($item.Summary)" -Tone 'info'
        }
        return
    }

    $reviewTitle = if ($PreviewOnly) { 'Preview setup changes' } else { 'Review setup changes' }
    while ($true) {
        $prompt = Get-SetupWebPromptBase -Kind 'review' -Title $reviewTitle -Blocks @($capture)
        $prompt['actions'] = $reviewItems
        $prompt['actionCount'] = $actionPlan.ActionCount
        $prompt['optionalActionCount'] = $actionPlan.OptionalActionCount
        $prompt['reviewOnlyCount'] = $actionPlan.ReviewOnlyCount
        $prompt['planNote'] = $ResourceChangeNote
        $prompt['doneLabel'] = if ($PreviewOnly) { 'Done previewing' } else { 'Done reviewing' }
        $promptId = Publish-SetupWebPrompt -Prompt $prompt

        $republish = $false
        while ($true) {
            $action = Read-SetupWebPromptAction -PromptId $promptId
            switch ([string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'action')) {
                'review' {
                    $operation = [string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'operation')
                    if ($operation -eq 'done') {
                        Complete-SetupWebPrompt
                        return
                    }
                    if ($operation -eq 'openItem') {
                        $selectedIndex = -1
                        $itemValue = Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'index'
                        if ([int]::TryParse([string]$itemValue, [ref]$selectedIndex) -and
                            $selectedIndex -ge 0 -and $selectedIndex -lt $actionPlan.Items.Count) {
                            $selectedItem = $actionPlan.Items[$selectedIndex]
                            if ($selectedItem.Kind -eq 'File') {
                                Show-SetupWebSideBySideDiff `
                                    -Title 'Repository file changes' `
                                    -FileChanges @($selectedItem.FileChange) `
                                    -PublicationTarget $PublicationTarget
                            }
                            else {
                                Show-SetupWebReviewActionDetails -ActionItem $selectedItem
                            }
                            $republish = $true
                            break
                        }
                    }
                }
                'back' { Invoke-SetupWebBackNavigation }
                'cancel' { Invoke-SetupWebCancelNavigation }
            }
            if ($republish) {
                break
            }
        }
    }
}

function ConvertTo-SetupWebActionOutcome {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Converts all setup outcomes to browser payload items.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$ActionOutcomes = @()
    )

    return @(
        foreach ($item in $ActionOutcomes) {
            [ordered]@{
                type     = [string]$item.Type
                icon     = [string]$item.Icon
                displayName = [string]$item.DisplayName
                parentName = [string]$item.ParentName
                parentIcon = [string]$item.ParentIcon
                groupName = [string]$item.GroupName
                groupIcon = [string]$item.GroupIcon
                operationName = [string]$item.OperationName
                label    = [string]$item.Label
                target   = [string]$item.Target
                summary  = [string]$item.Summary
                details  = [string]$item.Details
                outcome  = [string]$item.Outcome
                links    = @(
                    foreach ($link in @($item.Links)) {
                        [ordered]@{
                            label = [string]$link.Label
                            url   = [string]$link.Url
                        }
                    }
                )
            }
        }
    )
}

function Show-SetupWebCompletionScreen {
    <#
    .SYNOPSIS
        Browser replacement for Show-SetupCompletionScreen.
    .DESCRIPTION
        Publishes the completion page with summary values and next-step links. The page
        acknowledges the state so the process can exit after the browser rendered it;
        a missing acknowledgement times out without failing successful setup.
    .PARAMETER NextStepLinks
        URLs as strings, dictionaries or custom objects with Url and optional Label,
        Description or Text.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Heading,
        [Parameter(Mandatory)][string]$AccessLabel,
        [Parameter(Mandatory)][string]$AccessUrl,
        [Parameter()][hashtable]$SummaryValues,
        [Parameter()][array]$NextStepLinks,
        [Parameter()][AllowEmptyCollection()][object[]]$ActionOutcomes = @(),
        [Parameter()][AllowEmptyString()][string]$OutcomeMessage = ''
    )

    $summary = @()
    if ($SummaryValues -and $SummaryValues.Count -gt 0) {
        $summary = @(
            foreach ($entry in $SummaryValues.GetEnumerator()) {
                [ordered]@{
                    label = [string]$entry.Key
                    value = [string]$entry.Value
                }
            }
        )
    }

    $nextSteps = @(
        foreach ($nextStep in @($NextStepLinks)) {
            $nextStepUrl = $null
            $nextStepLabel = $null
            if ($nextStep -is [string]) {
                $nextStepUrl = $nextStep
                $nextStepLabel = $nextStep
            }
            elseif ($nextStep -is [System.Collections.IDictionary]) {
                if ($nextStep.Contains('Url')) { $nextStepUrl = [string]$nextStep['Url'] }
                if ($nextStep.Contains('Label') -and -not [string]::IsNullOrWhiteSpace([string]$nextStep['Label'])) {
                    $nextStepLabel = [string]$nextStep['Label']
                }
                elseif ($nextStep.Contains('Description') -and -not [string]::IsNullOrWhiteSpace([string]$nextStep['Description'])) {
                    $nextStepLabel = [string]$nextStep['Description']
                }
                elseif ($nextStep.Contains('Text') -and -not [string]::IsNullOrWhiteSpace([string]$nextStep['Text'])) {
                    $nextStepLabel = [string]$nextStep['Text']
                }
            }
            elseif ($null -ne $nextStep) {
                $nextStepUrl = [string](Get-OptionalObjectPropertyValue -InputObject $nextStep -PropertyName 'Url')
                foreach ($labelProperty in @('Label', 'Description', 'Text')) {
                    $candidate = [string](Get-OptionalObjectPropertyValue -InputObject $nextStep -PropertyName $labelProperty)
                    if (-not [string]::IsNullOrWhiteSpace($candidate)) {
                        $nextStepLabel = $candidate
                        break
                    }
                }
            }

            if ([string]::IsNullOrWhiteSpace($nextStepUrl)) {
                continue
            }
            if ([string]::IsNullOrWhiteSpace($nextStepLabel)) {
                $nextStepLabel = $nextStepUrl
            }

            [ordered]@{
                label = $nextStepLabel
                url   = $nextStepUrl
            }
        }
    )

    $script:SetupWebPendingGuidance = $null
    $script:SetupWebPendingBlocks = @()
    $prompt = Get-SetupWebPromptBase -Kind 'complete' -Title $Heading -Eyebrow 'Setup finished' -Blocks @()
    $prompt['heading'] = $Heading
    $prompt['summary'] = $summary
    $prompt['actionOutcomes'] = @(ConvertTo-SetupWebActionOutcome -ActionOutcomes $ActionOutcomes)
    $prompt['outcomeMessage'] = $OutcomeMessage
    $prompt['access'] = [ordered]@{
        label = $AccessLabel
        url   = $AccessUrl
    }
    $prompt['nextSteps'] = $nextSteps
    $script:SetupWebFinished = $true
    $script:SetupWebWizard = $null
    $script:SetupWebPrompt = $prompt
    $script:SetupWebBusy = $null
    $script:SetupWebInteractiveVersion = [long]$script:SetupWebInteractiveVersion + 1
    if (Get-Command Stop-SetupCopilotAgentRun -ErrorAction SilentlyContinue) { Stop-SetupCopilotAgentRun }
    Register-SetupLauncherTerminalState -Finished -Result (Get-SetupLauncherCompletionResult)
    Add-SetupWebActivity -Text $Heading -Tone 'success'
    Publish-SetupWebState -Force

    $promptId = [string]$prompt['id']
    try {
        [void](Read-SetupWebPromptAction -PromptId $promptId -TimeoutSeconds 60)
    }
    catch [System.OperationCanceledException] {
        Write-Verbose 'The browser did not acknowledge the completion screen before setup exited.'
    }
}

function Show-SetupWebFailure {
    <#
    .SYNOPSIS
        Publishes an unhandled setup failure to the browser before the host closes.
    .DESCRIPTION
        Entrypoint catch blocks use this in web mode so an unexpected exception does
        not leave the last working screen waiting forever. The exception type and
        message appear on the stop page; the full detail and source location are kept
        in the Activity drawer. No-op when browser setup is not active.
    .PARAMETER Title
        Stop-page heading.
    .PARAMETER ErrorRecord
        The unhandled error.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Title,
        [Parameter(Mandatory)][System.Management.Automation.ErrorRecord]$ErrorRecord
    )

    if ($null -eq (Get-SetupWebHost)) {
        return
    }

    $detail = "$($ErrorRecord.Exception.GetType().Name): $($ErrorRecord.Exception.Message)"
    Add-SetupWebActivity -Text "$Title - $detail" -Tone 'error'
    if ($ErrorRecord.InvocationInfo -and $ErrorRecord.InvocationInfo.PositionMessage) {
        Add-SetupWebActivity -Text $ErrorRecord.InvocationInfo.PositionMessage.Trim() -Tone 'muted'
    }
    $terminal = Get-Variable -Name 'SetupLauncherTerminalState' -Scope Script -ValueOnly -ErrorAction SilentlyContinue
    if ($null -eq $terminal) {
        Register-SetupLauncherTerminalState -ErrorMessage $detail
    }
    Show-SetupWebStopScreen -Title $Title -Message $detail
}

function Show-SetupWebStopScreen {
    <#
    .SYNOPSIS
        Publishes a final browser page when setup stops before completion.
    .PARAMETER Title
        Stop heading.
    .PARAMETER Message
        Explanation shown beneath the heading.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Title,
        [Parameter(Mandatory)][string]$Message,
        [Parameter()][AllowNull()][AllowEmptyCollection()][object[]]$ActionOutcomes,
        [Parameter()][AllowNull()][AllowEmptyString()][string]$OutcomeMessage
    )

    if ($null -eq (Get-SetupWebHost)) {
        return
    }

    if ($null -eq $ActionOutcomes -or $null -eq $OutcomeMessage) {
        $outcomeReport = Get-SetupReviewOutcomeReport
        if ($null -eq $ActionOutcomes) {
            $ActionOutcomes = @($outcomeReport.Items)
        }
        if ($null -eq $OutcomeMessage) {
            $OutcomeMessage = [string]$outcomeReport.Message
        }
    }

    $script:SetupWebPendingGuidance = $null
    $script:SetupWebPendingBlocks = @()
    $prompt = Get-SetupWebPromptBase -Kind 'stopped' -Title $Title -Eyebrow 'Setup stopped' -Blocks @()
    $prompt['message'] = $Message
    $prompt['actionOutcomes'] = @(ConvertTo-SetupWebActionOutcome -ActionOutcomes $ActionOutcomes)
    $prompt['outcomeMessage'] = $OutcomeMessage
    $script:SetupWebFinished = $true
    $script:SetupWebWizard = $null
    $script:SetupWebPrompt = $prompt
    $script:SetupWebBusy = $null
    $script:SetupWebInteractiveVersion = [long]$script:SetupWebInteractiveVersion + 1
    if (Get-Command Stop-SetupCopilotAgentRun -ErrorAction SilentlyContinue) { Stop-SetupCopilotAgentRun }
    $launcherStopState = Get-SetupLauncherStopState
    Register-SetupLauncherTerminalState -Cancelled:$launcherStopState.Cancelled -ErrorMessage $launcherStopState.Error
    Add-SetupWebActivity -Text $Title -Tone 'warn'
    Publish-SetupWebState -Force

    try {
        [void](Read-SetupWebPromptAction -PromptId ([string]$prompt['id']) -TimeoutSeconds 10)
    }
    catch [System.OperationCanceledException] {
        Write-Verbose 'The browser did not acknowledge the stopped screen before setup exited.'
    }
}

function Invoke-SetupWebStatus {
    <#
    .SYNOPSIS
        Browser replacement for Invoke-WithSpectreStatus.
    .DESCRIPTION
        Publishes the operation as busy activity, forwards a null status context to the
        callback, and returns the last non-string result. Captured stream records are
        mirrored into the activity drawer. Failures propagate after the busy state is
        cleared; Back and interrupt exceptions are never retried here.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Status,
        [Parameter(Mandatory)][scriptblock]$ScriptBlock,
        [Parameter()][switch]$CaptureOutputInPanel
    )

    if ($null -eq (Get-SetupWebHost)) {
        return (& $ScriptBlock $null)
    }

    $script:SetupWebBusy = $Status
    $script:SetupWebPrompt = $null
    Add-SetupWebActivity -Text $Status -Tone 'info'
    Publish-SetupWebState -Force

    try {
        if (-not $CaptureOutputInPanel) {
            return (& $ScriptBlock $null)
        }

        $capturedOutput = @(& { & $ScriptBlock $null } 6>&1 5>&1 4>&1 3>&1 2>&1)
        $capturedResult = $null
        foreach ($entry in $capturedOutput) {
            $tone = 'info'
            $text = $null
            if ($entry -is [System.Management.Automation.InformationRecord]) { $text = [string]$entry.MessageData; $tone = 'muted' }
            elseif ($entry -is [System.Management.Automation.WarningRecord]) { $text = [string]$entry.Message; $tone = 'warn' }
            elseif ($entry -is [System.Management.Automation.VerboseRecord]) { $text = [string]$entry.Message; $tone = 'muted' }
            elseif ($entry -is [System.Management.Automation.DebugRecord]) { $text = [string]$entry.Message; $tone = 'muted' }
            elseif ($entry -is [System.Management.Automation.ErrorRecord]) { $text = [string]$entry.ToString(); $tone = 'error' }
            elseif ($entry -is [string]) { $text = $entry; $tone = 'info' }

            if ($null -ne $text) {
                Add-SetupWebActivity -Text (ConvertFrom-SetupWebMarkup -Text $text) -Tone $tone
            }
            else {
                $capturedResult = $entry
            }
        }

        return $capturedResult
    }
    finally {
        $script:SetupWebBusy = $null
        Publish-SetupWebState -Force
    }
}

function Invoke-SetupWebErrorHandling {
    <#
    .SYNOPSIS
        Browser replacement for Invoke-WithErrorHandling.
    .DESCRIPTION
        Displays retry, optional skip and abort choices as a browser error card.
        Back propagates to the wizard. Headless runs rethrow instead of displaying a
        prompt they cannot answer.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][scriptblock]$ScriptBlock,
        [Parameter(Mandatory)][string]$OperationName,
        [Parameter()][switch]$AllowSkip,
        [Parameter()][string]$StatusMessage,
        [Parameter()][switch]$CaptureOutputInPanel
    )

    while ($true) {
        try {
            if ([string]::IsNullOrWhiteSpace($StatusMessage)) {
                return (& $ScriptBlock)
            }
            return Invoke-SetupWebStatus -Status $StatusMessage -ScriptBlock $ScriptBlock -CaptureOutputInPanel:$CaptureOutputInPanel
        }
        catch {
            if (Test-IsSetupWizardBackException -Exception $_.Exception) { throw }
            if (Test-IsUserInterruptException -Exception $_.Exception) { throw }

            $headlessMode = Get-Variable -Name 'headlessMode' -Scope Script -ValueOnly -ErrorAction SilentlyContinue
            if ($headlessMode) { throw }

            $details = [System.Collections.Generic.List[string]]::new()
            $details.Add("Error type: $($_.Exception.GetType().Name)")
            $details.Add("Error message: $($_.Exception.Message)")
            $innerException = $_.Exception.InnerException
            while ($null -ne $innerException -and $null -ne $innerException.InnerException) {
                $innerException = $innerException.InnerException
            }
            if ($innerException) {
                $details.Add("Inner error type: $($innerException.GetType().Name)")
                $details.Add("Inner error message: $($innerException.Message)")
                if ($innerException -is [System.Management.Automation.RuntimeException] -and $innerException.ErrorRecord) {
                    if ($innerException.ErrorRecord.InvocationInfo.PositionMessage) {
                        $details.Add("Inner location: $($innerException.ErrorRecord.InvocationInfo.PositionMessage.Trim())")
                    }
                    if ($innerException.ErrorRecord.ScriptStackTrace) {
                        $details.Add("Inner stack trace: $($innerException.ErrorRecord.ScriptStackTrace.Trim())")
                    }
                }
                elseif ($innerException.StackTrace) {
                    $details.Add("Inner stack trace: $($innerException.StackTrace.Trim())")
                }
            }
            if ($_.InvocationInfo.PositionMessage) {
                $details.Add("Location: $($_.InvocationInfo.PositionMessage.Trim())")
            }
            if ($_.ScriptStackTrace) {
                $details.Add("Stack trace: $($_.ScriptStackTrace.Trim())")
            }

            Add-SetupWebActivity -Text "Error in ${OperationName}: $($_.Exception.Message)" -Tone 'error'
            $options = @(
                [ordered]@{ id = 'retry'; label = 'Retry'; kind = 'primary' }
            )
            if ($AllowSkip) {
                $options += [ordered]@{ id = 'skip'; label = 'Skip (Not Recommended)'; kind = 'ghost' }
            }
            $options += [ordered]@{ id = 'abort'; label = 'Abort Setup'; kind = 'danger' }

            $prompt = Get-SetupWebPromptBase -Kind 'error' -Title "Error in $OperationName" -Eyebrow 'Setup error'
            $prompt['message'] = 'Choose how you would like to proceed. Setup selections remain available.'
            $prompt['details'] = @($details)
            $prompt['options'] = $options
            $promptId = Publish-SetupWebPrompt -Prompt $prompt

            $retryOperation = $false
            while ($true) {
                $action = Read-SetupWebPromptAction -PromptId $promptId
                switch ([string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'action')) {
                    'error' {
                        $decision = [string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'value')
                        switch ($decision) {
                            'retry' { $retryOperation = $true }
                            'skip' { Complete-SetupWebPrompt; return $null }
                            'abort' { throw "Setup aborted by user after error in $OperationName." }
                        }
                    }
                    'back' { Invoke-SetupWebBackNavigation }
                    'cancel' { Invoke-SetupWebCancelNavigation }
                }
                if ($retryOperation) {
                    break
                }
            }
            if ($retryOperation) {
                continue
            }
        }
    }
}

function Read-SetupWebDeviceCodeAuthentication {
    <#
    .SYNOPSIS
        Browser replacement for Invoke-SetupDeviceCodeAuthentication.
    .DESCRIPTION
        MSAL invokes the device-code callback on a thread without a PowerShell runspace,
        so the callback is compiled to call the C# host directly. The verification
        message therefore reaches the browser while this thread waits for the token.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Application,
        [Parameter(Mandatory)][string[]]$Scopes
    )

    $webHost = Get-SetupWebHost
    if ($null -eq $webHost) {
        throw 'Device-code sign-in requires the browser setup host.'
    }

    $prompt = Get-SetupWebPromptBase -Kind 'device' -Title 'Sign in to Microsoft' -Eyebrow 'Authentication'
    $prompt['message'] = 'Complete sign-in in your browser. The verification code is shown at the top of this page.'
    [void](Publish-SetupWebPrompt -Prompt $prompt)

    $server = $webHost.Server
    $server.ClearDeviceCode()
    $parameter = [System.Linq.Expressions.Expression]::Parameter([Microsoft.Identity.Client.DeviceCodeResult], 'deviceCodeResult')
    $messageProperty = [System.Linq.Expressions.Expression]::Property($parameter, 'Message')
    $publishMethod = $server.GetType().GetMethod('PublishDeviceCode', [Type[]]@([string]))
    $call = [System.Linq.Expressions.Expression]::Call([System.Linq.Expressions.Expression]::Constant($server), $publishMethod, $messageProperty)
    $body = [System.Linq.Expressions.Expression]::Block(
        $call,
        [System.Linq.Expressions.Expression]::Constant([System.Threading.Tasks.Task]::CompletedTask)
    )
    $lambda = [System.Linq.Expressions.Expression]::Lambda(
        [System.Func[Microsoft.Identity.Client.DeviceCodeResult, System.Threading.Tasks.Task]],
        $body,
        $parameter
    )
    $deviceCodeCallback = [System.Func[Microsoft.Identity.Client.DeviceCodeResult, System.Threading.Tasks.Task]]($lambda.Compile())

    try {
        return $Application.AcquireTokenWithDeviceCode($Scopes, $deviceCodeCallback).ExecuteAsync().GetAwaiter().GetResult()
    }
    finally {
        $server.ClearDeviceCode()
        $script:SetupWebPrompt = $null
        $script:SetupWebBusy = 'Completing sign-in...'
        Publish-SetupWebState -Force
    }
}
