param([switch]$SaveApiKey)

[Console]::InputEncoding = [Text.Encoding]::UTF8
[Console]::OutputEncoding = [Text.Encoding]::UTF8

function Invoke-ReviewAnalysis {
    param([string]$Review, [securestring]$ApiKey)

    if ([string]::IsNullOrWhiteSpace($Review)) {
        return @{ predicted_stars = $null; needs_review = $true; issues = @() }
    }

    $departments = 'Pha chế', 'Phục vụ', 'Vận hành', 'Vệ sinh', 'Quản lý'
    $promptPath = Join-Path $PSScriptRoot 'system-prompt-review.txt'
    $prompt = (Get-Content -LiteralPath $promptPath -Raw -Encoding UTF8 -ErrorAction Stop).Trim()
    $body = @{
        model = 'openai/gpt-oss-20b'
        messages = @(
            @{ role = 'system'; content = $prompt }
            @{ role = 'user'; content = $Review }
        )
        response_format = @{
            type = 'json_schema'
            json_schema = @{
                name = 'review_analysis'
                strict = $true
                schema = @{
                    type = 'object'
                    additionalProperties = $false
                    required = @('predicted_stars', 'needs_review', 'issues')
                    properties = @{
                        predicted_stars = @{ type = 'integer'; enum = @(1, 2, 3, 4, 5) }
                        needs_review = @{ type = 'boolean' }
                        issues = @{
                            type = 'array'
                            items = @{
                                type = 'object'
                                additionalProperties = $false
                                required = @('quote', 'department', 'action')
                                properties = @{
                                    quote = @{ type = 'string' }
                                    department = @{ type = 'string'; enum = $departments }
                                    action = @{ type = 'string' }
                                }
                            }
                        }
                    }
                }
            }
        }
        reasoning_effort = 'low'
        max_completion_tokens = 600
    } | ConvertTo-Json -Depth 16 -Compress

    $credential = [Net.NetworkCredential]::new('', $ApiKey)
    $request = @{
        Uri = 'https://api.groq.com/openai/v1/chat/completions'
        Method = 'Post'
        Headers = @{ Authorization = 'Bearer ' + $credential.Password }
        TimeoutSec = 60
        MaximumRedirection = 0
        ContentType = 'application/json; charset=utf-8'
        Body = [Text.Encoding]::UTF8.GetBytes($body)
        UseBasicParsing = $true
        ErrorAction = 'Stop'
    }
    $response = Invoke-WebRequest @request
    $json = [Text.Encoding]::UTF8.GetString($response.RawContentStream.ToArray())
    $completion = ConvertFrom-Json -InputObject $json -ErrorAction Stop
    $choice = $completion.choices | Select-Object -First 1
    if ($choice.finish_reason -ne 'stop' -or [string]::IsNullOrWhiteSpace($choice.message.content)) {
        throw 'Groq chưa trả JSON đầy đủ. Hãy thử lại.'
    }
    $result = $choice.message.content | ConvertFrom-Json -ErrorAction Stop
    if (($result.predicted_stars -isnot [long] -and $result.predicted_stars -isnot [int]) -or
        $result.predicted_stars -lt 1 -or $result.predicted_stars -gt 5 -or
        $result.needs_review -isnot [bool] -or $result.issues -isnot [array]) {
        throw 'Groq trả JSON sai cấu trúc.'
    }
    $verifiedIssues = foreach ($issue in $result.issues) {
        if ($issue.quote -isnot [string] -or [string]::IsNullOrWhiteSpace($issue.quote)) {
            Write-Warning 'Bỏ qua một góp ý vì thiếu câu trích.'
            $result.needs_review = $true
            continue
        }
        $quote = $issue.quote.Trim()
        if (-not $Review.Contains($quote)) {
            $words = $quote -split '\s+' | ForEach-Object { [regex]::Escape($_) }
            $matchedQuote = [regex]::Match($Review, ($words -join '\s+'), 'IgnoreCase,CultureInvariant')
            if (-not $matchedQuote.Success) {
                Write-Warning 'Bỏ qua một góp ý vì câu trích không khớp lời bình. Quản lý cần xem lại review gốc.'
                $result.needs_review = $true
                continue
            }
            $quote = $matchedQuote.Value
        }
        if ($issue.department -cnotin $departments -or $issue.action -isnot [string] -or
            [string]::IsNullOrWhiteSpace($issue.action)) {
            Write-Warning 'Bỏ qua một góp ý vì thiếu bộ phận hợp lệ hoặc việc đề xuất.'
            $result.needs_review = $true
            continue
        }
        $issue.quote = $quote
        $issue
    }
    $result.issues = @($verifiedIssues | Where-Object { $null -ne $_ })
    return $result
}

if ($MyInvocation.InvocationName -eq '.') { return }

$keyDirectory = Join-Path $env:LOCALAPPDATA 'CafeReviewMvp'
$keyPath = Join-Path $keyDirectory 'groq-key.dpapi'
$apiKey = $null

try {
    if ($SaveApiKey) {
        $apiKey = Read-Host 'Nhập Groq API key để lưu trên máy này' -AsSecureString
        if ($apiKey.Length -eq 0) { throw 'Bạn chưa nhập API key.' }
        $encryptedKey = ConvertFrom-SecureString -SecureString $apiKey -ErrorAction Stop
        New-Item -Path $keyDirectory -ItemType Directory -Force -ErrorAction Stop | Out-Null
        Set-Content -LiteralPath $keyPath -Value $encryptedKey -Encoding ASCII -ErrorAction Stop
        Write-Host 'Đã lưu key mã hóa cho tài khoản Windows hiện tại.'
        return
    }

    $sample = 'Cà phê ngon nhưng chờ 30 phút, toilet bẩn.'
    Write-Host "Review mẫu: $sample"
    $review = Read-Host 'Dán lời bình, nhấn Enter để dùng mẫu hoặc nhập /trong để thử review trống'
    if ($review -eq '/trong') {
        $review = ''
    } else {
        if ([string]::IsNullOrWhiteSpace($review)) { $review = $sample }
        if (-not [string]::IsNullOrWhiteSpace($env:GROQ_API_KEY)) {
            $apiKey = ConvertTo-SecureString -String $env:GROQ_API_KEY.Trim() -AsPlainText -Force
        } elseif (Test-Path -LiteralPath $keyPath -PathType Leaf) {
            try {
                $encryptedKey = Get-Content -LiteralPath $keyPath -Raw -ErrorAction Stop
                $apiKey = ConvertTo-SecureString -String $encryptedKey.Trim() -ErrorAction Stop
            } catch {
                throw 'Không đọc được key đã lưu. Chạy lại với -SaveApiKey để lưu key mới.'
            }
        } else {
            $apiKey = Read-Host 'Nhập Groq API key' -AsSecureString
        }
        if ($apiKey.Length -eq 0) { throw 'Bạn chưa nhập API key.' }
    }
    Invoke-ReviewAnalysis -Review $review -ApiKey $apiKey | ConvertTo-Json -Depth 8
} catch {
    $failure = $_
    $status = [int]$failure.Exception.Response.StatusCode
    $message = switch ($status) {
        401 { 'Key không hợp lệ hoặc không thuộc API Groq chính thức.' }
        402 { 'Tài khoản Groq không đủ số dư.' }
        413 { 'Lời bình quá dài so với hạn mức Groq. Hãy thử với đoạn ngắn hơn.' }
        429 { 'Quá nhiều yêu cầu. Hãy thử lại sau.' }
        default { $failure.Exception.Message }
    }
    $detail = $failure.ErrorDetails.Message
    if ($status -gt 0 -and $detail) {
        try {
            $groqMessage = (ConvertFrom-Json -InputObject $detail -ErrorAction Stop).error.message
            if ($groqMessage -is [string] -and $groqMessage.Trim()) {
                $message = $groqMessage
            }
        } catch {
            # Keep the local message when the response body is not JSON.
        }
    }
    if ($apiKey -and $apiKey.Length -gt 0) {
        $secret = [Net.NetworkCredential]::new('', $apiKey).Password
        $message = $message.Replace($secret, '[ẩn]')
    }
    if ($status -gt 0) { $message = "Groq HTTP ${status}: $message" }
    [Console]::Error.WriteLine($message)
    exit 1
} finally {
    if ($null -ne $apiKey) { $apiKey.Dispose() }
}
