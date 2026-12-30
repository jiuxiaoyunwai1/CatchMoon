using System.Globalization;
using System.Net;
using System.Net.Http.Headers;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace CatchMoonCore;

public sealed class CloudSyncConfig
{
    [JsonPropertyName("serverUrl")]
    public string ServerUrl { get; set; } = "";

    [JsonPropertyName("token")]
    public string Token { get; set; } = "";

    [JsonPropertyName("lastSyncedAt")]
    public double LastSyncedAt { get; set; } = 0;

    [JsonPropertyName("lastServerUpdatedMs")]
    public long LastServerUpdatedMs { get; set; } = 0;

    [JsonIgnore]
    public string NormalizedServerUrl
    {
        get
        {
            if (string.IsNullOrWhiteSpace(ServerUrl))
            {
                return "";
            }

            var trimmed = ServerUrl.Trim().TrimEnd('/');
            if (!Uri.TryCreate(trimmed, UriKind.Absolute, out var uri))
            {
                return "";
            }

            if (!string.Equals(uri.Scheme, Uri.UriSchemeHttps, StringComparison.OrdinalIgnoreCase)
                && !string.Equals(uri.Scheme, Uri.UriSchemeHttp, StringComparison.OrdinalIgnoreCase))
            {
                return "";
            }

            if (string.IsNullOrWhiteSpace(uri.Host))
            {
                return "";
            }

            return trimmed;
        }
    }

    [JsonIgnore]
    public bool IsConnected => !string.IsNullOrEmpty(NormalizedServerUrl) && !string.IsNullOrEmpty(Token);
}

public static class CloudSyncStore
{
    private const string FileName = "cloud-sync.json";

    private static readonly UTF8Encoding Utf8NoBom = new(encoderShouldEmitUTF8Identifier: false);

    private static readonly JsonSerializerOptions ReadJsonOptions = new()
    {
        PropertyNameCaseInsensitive = true,
    };

    private static readonly JsonSerializerOptions WriteJsonOptions = new()
    {
        WriteIndented = true,
    };

    public static string ConfigPath(string baseDirectory) =>
        Path.Combine(baseDirectory, FileName);

    public static CloudSyncConfig Load(string baseDirectory)
    {
        if (string.IsNullOrWhiteSpace(baseDirectory))
        {
            return new CloudSyncConfig();
        }

        var path = ConfigPath(baseDirectory);
        if (!File.Exists(path))
        {
            return new CloudSyncConfig();
        }

        try
        {
            var raw = File.ReadAllText(path, Utf8NoBom);
            return JsonSerializer.Deserialize<CloudSyncConfig>(raw, ReadJsonOptions) ?? new CloudSyncConfig();
        }
        catch (IOException)
        {
            return new CloudSyncConfig();
        }
        catch (UnauthorizedAccessException)
        {
            return new CloudSyncConfig();
        }
        catch (JsonException)
        {
            return new CloudSyncConfig();
        }
    }

    public static void Save(CloudSyncConfig config, string baseDirectory)
    {
        ArgumentNullException.ThrowIfNull(config);
        if (string.IsNullOrWhiteSpace(baseDirectory))
        {
            throw new ArgumentException("Base directory must not be empty.", nameof(baseDirectory));
        }

        Directory.CreateDirectory(baseDirectory);
        var targetPath = ConfigPath(baseDirectory);
        var json = JsonSerializer.Serialize(config, WriteJsonOptions);

        var tempPath = $"{targetPath}.{Guid.NewGuid():N}.tmp";
        try
        {
            File.WriteAllText(tempPath, json, Utf8NoBom);
            File.Move(tempPath, targetPath, overwrite: true);
        }
        catch
        {
            try
            {
                if (File.Exists(tempPath))
                {
                    File.Delete(tempPath);
                }
            }
            catch
            {
                // Ignore temp file cleanup failures.
            }

            throw;
        }
    }
}

public static class CloudSyncProtocol
{
    public static string GenerateState() =>
        Convert.ToHexString(RandomNumberGenerator.GetBytes(24)).ToLowerInvariant();

    public static string? BuildDesktopLoginUrl(string serverUrl, int port, string state)
    {
        var normalized = new CloudSyncConfig { ServerUrl = serverUrl ?? "" }.NormalizedServerUrl;
        if (string.IsNullOrEmpty(normalized) || port is <= 0 or > 65535 || string.IsNullOrWhiteSpace(state))
        {
            return null;
        }

        return $"{normalized}/api/auth/desktop-login?port={port}&state={Uri.EscapeDataString(state.Trim())}";
    }

    public static string? ValidateCallbackQuery(string? token, string? state, string expectedState)
    {
        if (string.IsNullOrWhiteSpace(token)
            || string.IsNullOrEmpty(state)
            || string.IsNullOrEmpty(expectedState))
        {
            return null;
        }

        var stateBytes = Encoding.UTF8.GetBytes(state);
        var expectedBytes = Encoding.UTF8.GetBytes(expectedState);
        if (!CryptographicOperations.FixedTimeEquals(stateBytes, expectedBytes))
        {
            return null;
        }

        return token.Trim();
    }
}

public sealed class LoopbackAuthListener : IDisposable
{
    private static readonly UTF8Encoding Utf8NoBom = new(encoderShouldEmitUTF8Identifier: false);

    private static readonly string SuccessHtml = """
        <!doctype html>
        <html lang="zh-CN">
        <head>
          <meta charset="utf-8" />
          <meta name="viewport" content="width=device-width,initial-scale=1" />
          <title>CatchMoon_Study - 登录成功</title>
          <style>
            body {
              margin: 0;
              min-height: 100vh;
              display: flex;
              align-items: center;
              justify-content: center;
              background: #fbf7f1;
              color: #493332;
              font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", "Microsoft YaHei UI", sans-serif;
            }
            .card {
              max-width: 420px;
              margin: 24px;
              padding: 28px 32px;
              border-radius: 16px;
              background: #fffdfa;
              border: 1px solid #eee2d9;
              box-shadow: 0 12px 32px rgba(73, 51, 50, 0.08);
              text-align: center;
            }
            h1 {
              margin: 0 0 10px;
              font-size: 20px;
              color: #a04e54;
            }
            p {
              margin: 0;
              font-size: 14px;
              line-height: 1.7;
              color: #785f5b;
            }
          </style>
        </head>
        <body>
          <div class="card">
            <h1>验证成功</h1>
            <p>登录成功，可以关闭此标签页并返回 CatchMoon_Study</p>
          </div>
        </body>
        </html>
        """;

    private static readonly string FailureHtml = """
        <!doctype html>
        <html lang="zh-CN">
        <head>
          <meta charset="utf-8" />
          <meta name="viewport" content="width=device-width,initial-scale=1" />
          <title>CatchMoon_Study - 验证失败</title>
          <style>
            body {
              margin: 0;
              min-height: 100vh;
              display: flex;
              align-items: center;
              justify-content: center;
              background: #fbf7f1;
              color: #493332;
              font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", "Microsoft YaHei UI", sans-serif;
            }
            .card {
              max-width: 420px;
              margin: 24px;
              padding: 28px 32px;
              border-radius: 16px;
              background: #fffdfa;
              border: 1px solid #eee2d9;
              text-align: center;
            }
            h1 { margin: 0 0 10px; font-size: 20px; color: #a04e54; }
            p { margin: 0; font-size: 14px; line-height: 1.7; color: #785f5b; }
          </style>
        </head>
        <body>
          <div class="card">
            <h1>验证未通过</h1>
            <p>回调参数无效或状态不匹配，请返回 CatchMoon_Study 重试。</p>
          </div>
        </body>
        </html>
        """;

    private readonly TcpListener _listener;
    private bool _disposed;

    public int Port { get; }
    public string State { get; }

    public LoopbackAuthListener(string? state = null)
    {
        State = string.IsNullOrWhiteSpace(state) ? CloudSyncProtocol.GenerateState() : state.Trim();
        _listener = new TcpListener(IPAddress.Loopback, 0);
        _listener.Start();
        Port = ((IPEndPoint)_listener.LocalEndpoint).Port;
    }

    public async Task<string?> WaitForTokenAsync(CancellationToken ct = default, TimeSpan? timeout = null)
    {
        using var timeoutCts = CancellationTokenSource.CreateLinkedTokenSource(ct);
        timeoutCts.CancelAfter(timeout ?? TimeSpan.FromSeconds(120));
        var token = timeoutCts.Token;

        try
        {
            while (!token.IsCancellationRequested)
            {
                using var client = await _listener.AcceptTcpClientAsync(token).ConfigureAwait(false);
                var validatedToken = await HandleClientAsync(client, token).ConfigureAwait(false);
                if (!string.IsNullOrEmpty(validatedToken))
                {
                    return validatedToken;
                }
            }
        }
        catch (OperationCanceledException)
        {
            // Timed out or cancelled by caller.
        }
        catch (ObjectDisposedException)
        {
            // Listener disposed while waiting.
        }
        catch (SocketException)
        {
            // Listener stopped while waiting.
        }

        return null;
    }

    private async Task<string?> HandleClientAsync(TcpClient client, CancellationToken ct)
    {
        try
        {
            using var readCts = CancellationTokenSource.CreateLinkedTokenSource(ct);
            readCts.CancelAfter(TimeSpan.FromSeconds(5));

            using var stream = client.GetStream();
            var requestLine = await ReadRequestLineAsync(stream, readCts.Token).ConfigureAwait(false);
            if (string.IsNullOrWhiteSpace(requestLine))
            {
                return null;
            }

            var parts = requestLine.Split(' ', StringSplitOptions.RemoveEmptyEntries);
            if (parts.Length < 2)
            {
                await WriteHttpResponseAsync(stream, 400, "Bad Request", FailureHtml, readCts.Token).ConfigureAwait(false);
                return null;
            }

            var method = parts[0];
            var target = parts[1];

            var queryIndex = target.IndexOf('?');
            var path = queryIndex >= 0 ? target[..queryIndex] : target;
            var query = queryIndex >= 0 ? target[(queryIndex + 1)..] : "";

            if (string.Equals(method, "OPTIONS", StringComparison.OrdinalIgnoreCase)
                || string.Equals(path, "/favicon.ico", StringComparison.OrdinalIgnoreCase))
            {
                await WriteEmptyResponseAsync(stream, 204, "No Content", readCts.Token).ConfigureAwait(false);
                return null;
            }

            if (!string.Equals(method, "GET", StringComparison.OrdinalIgnoreCase)
                || !string.Equals(path, "/callback", StringComparison.OrdinalIgnoreCase))
            {
                await WriteEmptyResponseAsync(stream, 404, "Not Found", readCts.Token).ConfigureAwait(false);
                return null;
            }

            var queryParams = ParseQueryString(query);
            queryParams.TryGetValue("token", out var rawToken);
            queryParams.TryGetValue("state", out var rawState);

            var validated = CloudSyncProtocol.ValidateCallbackQuery(rawToken, rawState, State);
            if (!string.IsNullOrEmpty(validated))
            {
                await WriteHttpResponseAsync(stream, 200, "OK", SuccessHtml, readCts.Token).ConfigureAwait(false);
                return validated;
            }

            await WriteHttpResponseAsync(stream, 400, "Bad Request", FailureHtml, readCts.Token).ConfigureAwait(false);
            return null;
        }
        catch
        {
            return null;
        }
    }

    private static async Task<string?> ReadRequestLineAsync(NetworkStream stream, CancellationToken ct)
    {
        var buffer = new byte[8192];
        var total = 0;

        while (total < buffer.Length)
        {
            var bytesRead = await stream.ReadAsync(buffer.AsMemory(total, buffer.Length - total), ct).ConfigureAwait(false);
            if (bytesRead <= 0)
            {
                break;
            }

            total += bytesRead;
            var text = Encoding.ASCII.GetString(buffer, 0, total);
            var lineEnd = text.IndexOf("\r\n", StringComparison.Ordinal);
            if (lineEnd >= 0)
            {
                return text[..lineEnd];
            }

            var lfEnd = text.IndexOf('\n');
            if (lfEnd >= 0)
            {
                return text[..lfEnd].TrimEnd('\r');
            }
        }

        if (total == 0)
        {
            return null;
        }

        return Encoding.ASCII.GetString(buffer, 0, total).Trim();
    }

    private static Dictionary<string, string> ParseQueryString(string query)
    {
        var result = new Dictionary<string, string>(StringComparer.Ordinal);
        if (string.IsNullOrEmpty(query))
        {
            return result;
        }

        var pairs = query.Split('&', StringSplitOptions.RemoveEmptyEntries);
        foreach (var pair in pairs)
        {
            var eq = pair.IndexOf('=');
            if (eq < 0)
            {
                var keyOnly = SafeUnescape(pair);
                if (!string.IsNullOrEmpty(keyOnly))
                {
                    result[keyOnly] = "";
                }

                continue;
            }

            var key = SafeUnescape(pair[..eq]);
            var val = SafeUnescape(pair[(eq + 1)..]);
            if (!string.IsNullOrEmpty(key))
            {
                result[key] = val;
            }
        }

        return result;
    }

    private static string SafeUnescape(string value)
    {
        try
        {
            return Uri.UnescapeDataString(value);
        }
        catch
        {
            return value;
        }
    }

    private static async Task WriteHttpResponseAsync(
        NetworkStream stream,
        int statusCode,
        string reasonPhrase,
        string htmlBody,
        CancellationToken ct)
    {
        var bodyBytes = Utf8NoBom.GetBytes(htmlBody);
        var header =
            $"HTTP/1.1 {statusCode} {reasonPhrase}\r\n" +
            "Content-Type: text/html; charset=utf-8\r\n" +
            $"Content-Length: {bodyBytes.Length}\r\n" +
            "Cache-Control: no-store\r\n" +
            "Connection: close\r\n\r\n";
        var headerBytes = Encoding.ASCII.GetBytes(header);

        await stream.WriteAsync(headerBytes, ct).ConfigureAwait(false);
        await stream.WriteAsync(bodyBytes, ct).ConfigureAwait(false);
        await stream.FlushAsync(ct).ConfigureAwait(false);
    }

    private static async Task WriteEmptyResponseAsync(
        NetworkStream stream,
        int statusCode,
        string reasonPhrase,
        CancellationToken ct)
    {
        var header =
            $"HTTP/1.1 {statusCode} {reasonPhrase}\r\n" +
            "Content-Length: 0\r\n" +
            "Connection: close\r\n\r\n";
        var headerBytes = Encoding.ASCII.GetBytes(header);

        await stream.WriteAsync(headerBytes, ct).ConfigureAwait(false);
        await stream.FlushAsync(ct).ConfigureAwait(false);
    }

    public void Dispose()
    {
        if (_disposed)
        {
            return;
        }

        _disposed = true;
        try
        {
            _listener.Stop();
        }
        catch
        {
            // Ignore shutdown errors on loopback socket.
        }
    }
}

public enum CloudPullStatus
{
    Updated,
    NoRemoteData,
    Unauthorized,
    Failed,
}

public sealed record CloudPullResult(
    CloudPullStatus Status,
    string? RawJson = null,
    string? ErrorMessage = null,
    long ServerUpdatedMs = 0);

public static class CloudSyncClient
{
    private static readonly HttpClient Http = new()
    {
        Timeout = TimeSpan.FromSeconds(20),
    };

    public static bool ShouldApplyRemote(long serverUpdatedMs, long lastServerUpdatedMs, bool force) =>
        force || serverUpdatedMs <= 0 || serverUpdatedMs > lastServerUpdatedMs;

    public static async Task<CloudPullResult> PullAsync(CloudSyncConfig config, CancellationToken ct = default)
    {
        if (config is null || !config.IsConnected)
        {
            return new CloudPullResult(CloudPullStatus.Failed, ErrorMessage: "尚未配置云端同步");
        }

        var token = config.Token.Trim();
        var endpoint = $"{config.NormalizedServerUrl}/api/sync";

        try
        {
            using var request = new HttpRequestMessage(HttpMethod.Get, endpoint);
            request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", token);
            request.Headers.Accept.Add(new MediaTypeWithQualityHeaderValue("application/json"));

            using var response = await Http.SendAsync(request, HttpCompletionOption.ResponseContentRead, ct)
                .ConfigureAwait(false);

            if (response.StatusCode is HttpStatusCode.Unauthorized or HttpStatusCode.Forbidden)
            {
                return new CloudPullResult(CloudPullStatus.Unauthorized, ErrorMessage: "云端登录状态已失效，请重新验证");
            }

            if (response.StatusCode is HttpStatusCode.NoContent or HttpStatusCode.NotFound)
            {
                return new CloudPullResult(CloudPullStatus.NoRemoteData);
            }

            if (!response.IsSuccessStatusCode)
            {
                return new CloudPullResult(
                    CloudPullStatus.Failed,
                    ErrorMessage: $"云端拉取失败（HTTP {(int)response.StatusCode}）");
            }

            var serverUpdatedMs = TryParseServerUpdatedMsHeader(response);
            var body = await response.Content.ReadAsStringAsync(ct).ConfigureAwait(false);
            return ExtractStudyJsonFromSyncBody(body, serverUpdatedMs);
        }
        catch (FormatException)
        {
            return new CloudPullResult(CloudPullStatus.Unauthorized, ErrorMessage: "云端令牌格式无效，请重新验证");
        }
        catch (OperationCanceledException) when (ct.IsCancellationRequested)
        {
            return new CloudPullResult(CloudPullStatus.Failed, ErrorMessage: "已取消同步请求");
        }
        catch (TaskCanceledException)
        {
            return new CloudPullResult(CloudPullStatus.Failed, ErrorMessage: "连接云端超时，请检查网络或服务器地址");
        }
        catch (HttpRequestException ex)
        {
            return new CloudPullResult(CloudPullStatus.Failed, ErrorMessage: $"无法连接云端服务：{ex.Message}");
        }
        catch (Exception ex)
        {
            return new CloudPullResult(CloudPullStatus.Failed, ErrorMessage: $"云端拉取异常：{ex.Message}");
        }
    }

    public static async Task<(bool Ok, bool Unauthorized, long UpdatedMs, string? Error)> PushAsync(
        CloudSyncConfig config,
        string rawJson,
        CancellationToken ct = default)
    {
        if (config is null || !config.IsConnected)
        {
            return (false, false, 0L, "尚未配置云端同步");
        }

        if (string.IsNullOrWhiteSpace(rawJson))
        {
            return (false, false, 0L, "本地暂无可同步的学习数据");
        }

        var token = config.Token.Trim();
        var endpoint = $"{config.NormalizedServerUrl}/api/sync";

        try
        {
            using var request = new HttpRequestMessage(HttpMethod.Put, endpoint);
            request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", token);
            request.Headers.Accept.Add(new MediaTypeWithQualityHeaderValue("application/json"));
            request.Content = new StringContent(rawJson, Encoding.UTF8, "application/json");

            using var response = await Http.SendAsync(request, HttpCompletionOption.ResponseContentRead, ct)
                .ConfigureAwait(false);

            if (response.StatusCode is HttpStatusCode.Unauthorized or HttpStatusCode.Forbidden)
            {
                return (false, true, 0L, "云端登录状态已失效，请重新验证");
            }

            if (!response.IsSuccessStatusCode)
            {
                return (false, false, 0L, $"云端上传失败（HTTP {(int)response.StatusCode}）");
            }

            long updatedMs = 0;
            try
            {
                var responseBody = await response.Content.ReadAsStringAsync(ct).ConfigureAwait(false);
                updatedMs = ExtractUpdatedMsFromPushBody(responseBody);
            }
            catch
            {
                // Ignore response body read/parse errors after a successful push.
            }

            return (true, false, updatedMs, null);
        }
        catch (FormatException)
        {
            return (false, true, 0L, "云端令牌格式无效，请重新验证");
        }
        catch (OperationCanceledException) when (ct.IsCancellationRequested)
        {
            return (false, false, 0L, "已取消上传请求");
        }
        catch (TaskCanceledException)
        {
            return (false, false, 0L, "上传超时，请稍后重试");
        }
        catch (HttpRequestException ex)
        {
            return (false, false, 0L, $"无法连接云端服务：{ex.Message}");
        }
        catch (Exception ex)
        {
            return (false, false, 0L, $"云端上传异常：{ex.Message}");
        }
    }

    private static long TryParseServerUpdatedMsHeader(HttpResponseMessage response)
    {
        if (!response.Headers.TryGetValues("X-Sync-Updated-Ms", out var values))
        {
            return 0;
        }

        foreach (var value in values)
        {
            if (!string.IsNullOrWhiteSpace(value)
                && long.TryParse(value.Trim(), NumberStyles.Integer, CultureInfo.InvariantCulture, out var parsed)
                && parsed > 0)
            {
                return parsed;
            }
        }

        return 0;
    }

    private static long ExtractUpdatedMsFromPushBody(string body)
    {
        if (string.IsNullOrWhiteSpace(body))
        {
            return 0;
        }

        try
        {
            using var doc = JsonDocument.Parse(body);
            var root = doc.RootElement;
            if (root.ValueKind != JsonValueKind.Object)
            {
                return 0;
            }

            if (!root.TryGetProperty("updatedMs", out var updatedProp))
            {
                return 0;
            }

            if (updatedProp.ValueKind == JsonValueKind.Number)
            {
                if (updatedProp.TryGetInt64(out var ms))
                {
                    return ms > 0 ? ms : 0;
                }

                if (updatedProp.TryGetDouble(out var d) && d > 0)
                {
                    return (long)d;
                }
            }
            else if (updatedProp.ValueKind == JsonValueKind.String
                && long.TryParse(updatedProp.GetString()?.Trim(), NumberStyles.Integer, CultureInfo.InvariantCulture, out var parsed)
                && parsed > 0)
            {
                return parsed;
            }

            return 0;
        }
        catch (JsonException)
        {
            return 0;
        }
    }

    private static CloudPullResult ExtractStudyJsonFromSyncBody(string body, long serverUpdatedMs = 0)
    {
        if (string.IsNullOrWhiteSpace(body))
        {
            return new CloudPullResult(CloudPullStatus.NoRemoteData);
        }

        try
        {
            using var doc = JsonDocument.Parse(body);
            var root = doc.RootElement;

            if (root.ValueKind == JsonValueKind.Null)
            {
                return new CloudPullResult(CloudPullStatus.NoRemoteData);
            }

            if (root.ValueKind != JsonValueKind.Object)
            {
                return new CloudPullResult(CloudPullStatus.Failed, ErrorMessage: "云端返回的数据格式无效");
            }

            if (root.TryGetProperty("data", out var dataProp))
            {
                if (dataProp.ValueKind is JsonValueKind.Null or JsonValueKind.Undefined)
                {
                    return new CloudPullResult(CloudPullStatus.NoRemoteData);
                }

                if (dataProp.ValueKind == JsonValueKind.String)
                {
                    var inner = dataProp.GetString();
                    if (string.IsNullOrWhiteSpace(inner))
                    {
                        return new CloudPullResult(CloudPullStatus.NoRemoteData);
                    }

                    using var innerDoc = JsonDocument.Parse(inner);
                    if (innerDoc.RootElement.ValueKind != JsonValueKind.Object)
                    {
                        return new CloudPullResult(CloudPullStatus.Failed, ErrorMessage: "云端同步内容不是有效的学习数据");
                    }

                    return new CloudPullResult(CloudPullStatus.Updated, RawJson: inner.Trim(), ServerUpdatedMs: serverUpdatedMs);
                }

                if (dataProp.ValueKind == JsonValueKind.Object)
                {
                    var raw = dataProp.GetRawText();
                    return string.IsNullOrWhiteSpace(raw) || raw == "{}"
                        ? new CloudPullResult(CloudPullStatus.NoRemoteData)
                        : new CloudPullResult(CloudPullStatus.Updated, RawJson: raw, ServerUpdatedMs: serverUpdatedMs);
                }

                return new CloudPullResult(CloudPullStatus.Failed, ErrorMessage: "云端同步字段格式无效");
            }

            var trimmed = body.Trim();
            return trimmed == "{}"
                ? new CloudPullResult(CloudPullStatus.NoRemoteData)
                : new CloudPullResult(CloudPullStatus.Updated, RawJson: trimmed, ServerUpdatedMs: serverUpdatedMs);
        }
        catch (JsonException)
        {
            return new CloudPullResult(CloudPullStatus.Failed, ErrorMessage: "无法解析云端返回的 JSON 数据");
        }
    }
}
