param(
    [int]$Port = 8080
)

$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$dataDir = Join-Path $root "data"
$dbPath = Join-Path $dataDir "portal-db.json"
$seedPath = Join-Path $dataDir "portal-seed.json"
$prefix = "http://localhost:$Port/"

if (-not (Test-Path $dataDir)) {
    New-Item -ItemType Directory -Path $dataDir -Force | Out-Null
}

# Preserve a clean copy of the exact 20-incident baseline seed
if ((Test-Path $dbPath) -and (-not (Test-Path $seedPath))) {
    Copy-Item -Path $dbPath -Destination $seedPath -Force
}

function Read-Db {
    if (-not (Test-Path $dbPath)) {
        if (Test-Path $seedPath) {
            Copy-Item -Path $seedPath -Destination $dbPath -Force
        } else {
            $empty = @{
                nextIdNumber = 1001
                users = @()
                notifications = @()
                activityLog = @()
                incidents = @()
            }
            Write-Db $empty
        }
    }
    $raw = Get-Content -Path $dbPath -Raw -Encoding UTF8
    $db = $raw | ConvertFrom-Json
    # Ensure array properties remain arrays even when 0 or 1 items
    if ($null -eq $db.incidents) { $db | Add-Member -NotePropertyName incidents -NotePropertyValue @() -Force }
    if ($null -eq $db.users) { $db | Add-Member -NotePropertyName users -NotePropertyValue @() -Force }
    if ($null -eq $db.notifications) { $db | Add-Member -NotePropertyName notifications -NotePropertyValue @() -Force }
    if ($null -eq $db.activityLog) { $db | Add-Member -NotePropertyName activityLog -NotePropertyValue @() -Force }
    return $db
}

function Write-Db($db) {
    $json = $db | ConvertTo-Json -Depth 12
    [System.IO.File]::WriteAllText($dbPath, $json, [System.Text.Encoding]::UTF8)
}

function Send-Json($response, [int]$statusCode, $payload) {
    $response.StatusCode = $statusCode
    $response.ContentType = "application/json; charset=utf-8"
    $response.Headers.Add("Cache-Control", "no-store")
    $json = $payload | ConvertTo-Json -Depth 12
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)
    $response.ContentLength64 = $bytes.Length
    $response.OutputStream.Write($bytes, 0, $bytes.Length)
}

function Read-BodyJson($request) {
    $reader = New-Object System.IO.StreamReader($request.InputStream, [System.Text.Encoding]::UTF8)
    $body = $reader.ReadToEnd()
    $reader.Close()
    if ([string]::IsNullOrWhiteSpace($body)) { return $null }
    return ($body | ConvertFrom-Json)
}

$mimeTypes = @{
    ".html" = "text/html; charset=utf-8"
    ".htm"  = "text/html; charset=utf-8"
    ".css"  = "text/css; charset=utf-8"
    ".js"   = "application/javascript; charset=utf-8"
    ".json" = "application/json; charset=utf-8"
    ".md"   = "text/plain; charset=utf-8"
    ".svg"  = "image/svg+xml"
    ".png"  = "image/png"
    ".jpg"  = "image/jpeg"
    ".ico"  = "image/x-icon"
}

$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add($prefix)
$listener.Start()
Write-Output "CyberShield SOC API & Portal running at $prefix (DB: $dbPath)"

try {
    while ($listener.IsListening) {
        $context = $listener.GetContext()
        $request = $context.Request
        $response = $context.Response
        $method = $request.HttpMethod.ToUpperInvariant()
        $path = $request.Url.LocalPath

        $response.Headers.Add("Access-Control-Allow-Origin", "*")
        $response.Headers.Add("Access-Control-Allow-Methods", "GET, POST, PUT, PATCH, DELETE, OPTIONS")
        $response.Headers.Add("Access-Control-Allow-Headers", "Content-Type")

        if ($method -eq "OPTIONS") {
            $response.StatusCode = 204
            $response.OutputStream.Close()
            continue
        }

        try {
            if ($path -eq "/api/health" -and $method -eq "GET") {
                $db = Read-Db
                $incidents = @($db.incidents)
                Send-Json $response 200 @{
                    ok = $true
                    database = "Persistent JSON File DB"
                    incidentCount = $incidents.Count
                    userCount = @($db.users).Count
                }
            }
            elseif ($path -eq "/api/bootstrap" -and $method -eq "GET") {
                $db = Read-Db
                Send-Json $response 200 @{
                    ok = $true
                    incidents = @($db.incidents)
                    nextIdNumber = [int]$db.nextIdNumber
                    notifications = @($db.notifications)
                    activityLog = @($db.activityLog)
                }
            }
            elseif ($path -eq "/api/incidents" -and $method -eq "GET") {
                $db = Read-Db
                Send-Json $response 200 @{
                    ok = $true
                    incidents = @($db.incidents)
                    nextIdNumber = [int]$db.nextIdNumber
                }
            }
            elseif ($path -eq "/api/incidents" -and $method -eq "POST") {
                $payload = Read-BodyJson $request
                if ($null -eq $payload -or [string]::IsNullOrWhiteSpace($payload.title)) {
                    Send-Json $response 400 @{ ok = $false; error = "Invalid incident payload." }
                } else {
                    $db = Read-Db
                    $nowIso = (Get-Date).ToUniversalTime().ToString("o")
                    $year = (Get-Date).Year
                    $newId = "INC-$year-$($db.nextIdNumber)"
                    $db.nextIdNumber = [int]$db.nextIdNumber + 1

                    $incident = [PSCustomObject]@{
                        id = $newId
                        reporter = [string]$payload.reporter
                        email = [string]$payload.email
                        title = [string]$payload.title
                        category = [string]$payload.category
                        description = [string]$payload.description
                        dateTime = [string]$payload.dateTime
                        system = [string]$payload.system
                        severity = [string]$payload.severity
                        evidence = if ($payload.evidence) { [string]$payload.evidence } else { "No attachment provided" }
                        status = "Reported"
                        assignedTo = if ($payload.assignedTo) { [string]$payload.assignedTo } else { "Unassigned" }
                        investigationNotes = @()
                        updatedAt = $nowIso
                        history = @(
                            [PSCustomObject]@{
                                action = "Incident reported by $($payload.reporter)"
                                at = $nowIso
                            }
                        )
                    }

                    $db.incidents = @($incident) + @($db.incidents)

                    $notif = [PSCustomObject]@{
                        id = "notif-" + [Guid]::NewGuid().ToString("N").Substring(0, 8)
                        incidentId = $newId
                        title = "New $($incident.severity) Severity Incident"
                        message = "$newId — $($incident.title) ($($incident.category))."
                        severity = $incident.severity
                        read = $false
                        createdAt = $nowIso
                    }
                    $db.notifications = (@($notif) + @($db.notifications)) | Select-Object -First 30

                    $act = [PSCustomObject]@{
                        id = "act-" + [Guid]::NewGuid().ToString("N").Substring(0, 8)
                        incidentId = $newId
                        action = "Incident reported by $($incident.reporter) ($($incident.severity) · $($incident.category))"
                        actor = $incident.reporter
                        at = $nowIso
                    }
                    $db.activityLog = (@($act) + @($db.activityLog)) | Select-Object -First 50

                    Write-Db $db
                    Send-Json $response 201 @{
                        ok = $true
                        incident = $incident
                        nextIdNumber = [int]$db.nextIdNumber
                        notification = $notif
                        activity = $act
                    }
                }
            }
            elseif ($path -match "^/api/incidents/([^/]+)$" -and ($method -eq "PATCH" -or $method -eq "PUT")) {
                $targetId = [Uri]::UnescapeDataString($Matches[1])
                $payload = Read-BodyJson $request
                $db = Read-Db
                $inc = @($db.incidents) | Where-Object { $_.id -eq $targetId } | Select-Object -First 1
                if ($null -eq $inc) {
                    Send-Json $response 404 @{ ok = $false; error = "Incident not found." }
                } else {
                    $nowIso = (Get-Date).ToUniversalTime().ToString("o")
                    $actor = if ($payload.actor) { [string]$payload.actor } else { "SOC Admin" }
                    $newHistory = @($inc.history)
                    $newNotifs = @($db.notifications)
                    $newActs = @($db.activityLog)

                    if ($null -ne $payload.status -and $payload.status -ne $inc.status) {
                        $oldSt = $inc.status
                        $inc.status = [string]$payload.status
                        $histMsg = "Status changed from $oldSt to $($inc.status) by $actor"
                        $newHistory = @([PSCustomObject]@{ action = $histMsg; at = $nowIso }) + $newHistory
                        $newActs = @([PSCustomObject]@{ id = "act-" + [Guid]::NewGuid().ToString("N").Substring(0, 8); incidentId = $targetId; action = $histMsg; actor = $actor; at = $nowIso }) + $newActs
                        $newNotifs = @([PSCustomObject]@{ id = "notif-" + [Guid]::NewGuid().ToString("N").Substring(0, 8); incidentId = $targetId; title = "Status Updated: $($inc.status)"; message = "$targetId moved from $oldSt to $($inc.status)."; severity = $inc.severity; read = $false; createdAt = $nowIso }) + $newNotifs
                    }

                    if ($null -ne $payload.assignedTo -and $payload.assignedTo -ne $inc.assignedTo) {
                        $inc.assignedTo = [string]$payload.assignedTo
                        $histMsg = "Assigned to $($inc.assignedTo) by $actor"
                        $newHistory = @([PSCustomObject]@{ action = $histMsg; at = $nowIso }) + $newHistory
                        $newActs = @([PSCustomObject]@{ id = "act-" + [Guid]::NewGuid().ToString("N").Substring(0, 8); incidentId = $targetId; action = $histMsg; actor = $actor; at = $nowIso }) + $newActs
                    }

                    if ($null -ne $payload.note -and -not [string]::IsNullOrWhiteSpace($payload.note)) {
                        $noteObj = [PSCustomObject]@{
                            text = [string]$payload.note
                            author = $actor
                            at = $nowIso
                        }
                        $existingNotes = if ($null -ne $inc.investigationNotes) { @($inc.investigationNotes) } else { @() }
                        $inc | Add-Member -NotePropertyName investigationNotes -NotePropertyValue (@($noteObj) + $existingNotes) -Force
                        $histMsg = "Investigation note added by $actor"
                        $newHistory = @([PSCustomObject]@{ action = $histMsg; at = $nowIso }) + $newHistory
                        $newActs = @([PSCustomObject]@{ id = "act-" + [Guid]::NewGuid().ToString("N").Substring(0, 8); incidentId = $targetId; action = "$histMsg on $targetId"; actor = $actor; at = $nowIso }) + $newActs
                    }

                    $inc.history = $newHistory
                    $inc.updatedAt = $nowIso
                    $db.notifications = @($newNotifs | Select-Object -First 30)
                    $db.activityLog = @($newActs | Select-Object -First 50)
                    Write-Db $db
                    Send-Json $response 200 @{
                        ok = $true
                        incident = $inc
                        notifications = @($db.notifications)
                        activityLog = @($db.activityLog)
                    }
                }
            }
            elseif ($path -match "^/api/incidents/([^/]+)$" -and $method -eq "DELETE") {
                $targetId = [Uri]::UnescapeDataString($Matches[1])
                $db = Read-Db
                $before = @($db.incidents).Count
                $db.incidents = @(@($db.incidents) | Where-Object { $_.id -ne $targetId })
                if (@($db.incidents).Count -eq $before) {
                    Send-Json $response 404 @{ ok = $false; error = "Incident not found." }
                } else {
                    $nowIso = (Get-Date).ToUniversalTime().ToString("o")
                    $act = [PSCustomObject]@{
                        id = "act-" + [Guid]::NewGuid().ToString("N").Substring(0, 8)
                        incidentId = $targetId
                        action = "Incident $targetId permanently deleted"
                        actor = "SOC Admin"
                        at = $nowIso
                    }
                    $db.activityLog = (@($act) + @($db.activityLog)) | Select-Object -First 50
                    Write-Db $db
                    Send-Json $response 200 @{ ok = $true; deletedId = $targetId; activityLog = @($db.activityLog) }
                }
            }
            elseif ($path -eq "/api/notifications/read" -and $method -eq "POST") {
                $db = Read-Db
                foreach ($n in @($db.notifications)) {
                    $n.read = $true
                }
                Write-Db $db
                Send-Json $response 200 @{ ok = $true; notifications = @($db.notifications) }
            }
            elseif ($path -eq "/api/reset" -and $method -eq "POST") {
                $payload = Read-BodyJson $request
                $mode = if ($payload -and $payload.mode) { [string]$payload.mode } else { "seed" }
                $db = Read-Db
                if ($mode -eq "clear") {
                    $db.incidents = @()
                    $db.nextIdNumber = 1001
                    $db.notifications = @()
                    $db.activityLog = @([PSCustomObject]@{ id = "act-clr"; incidentId = ""; action = "All incident records cleared"; actor = "SOC Admin"; at = (Get-Date).ToUniversalTime().ToString("o") })
                    Write-Db $db
                } elseif (Test-Path $seedPath) {
                    $seed = (Get-Content -Path $seedPath -Raw -Encoding UTF8) | ConvertFrom-Json
                    $db.incidents = @($seed.incidents)
                    $db.nextIdNumber = [int]$seed.nextIdNumber
                    $db.notifications = @($seed.notifications)
                    $db.activityLog = @($seed.activityLog)
                    Write-Db $db
                }
                Send-Json $response 200 @{
                    ok = $true
                    incidents = @($db.incidents)
                    nextIdNumber = [int]$db.nextIdNumber
                    notifications = @($db.notifications)
                    activityLog = @($db.activityLog)
                }
            }
            elseif ($path -eq "/api/auth/register" -and $method -eq "POST") {
                $payload = Read-BodyJson $request
                $email = ([string]$payload.email).Trim().ToLowerInvariant()
                if ([string]::IsNullOrWhiteSpace($payload.name) -or [string]::IsNullOrWhiteSpace($email) -or ([string]$payload.password).Length -lt 6) {
                    Send-Json $response 400 @{ ok = $false; error = "Valid name, email, and 6+ char password are required." }
                } else {
                    $db = Read-Db
                    $exists = @($db.users) | Where-Object { ([string]$_.email).ToLowerInvariant() -eq $email } | Select-Object -First 1
                    if ($null -ne $exists) {
                        Send-Json $response 409 @{ ok = $false; error = "An account with this email already exists." }
                    } else {
                        $nowIso = (Get-Date).ToUniversalTime().ToString("o")
                        $user = [PSCustomObject]@{
                            name = ([string]$payload.name).Trim()
                            email = $email
                            role = if ($payload.role) { ([string]$payload.role).Trim() } else { "Security Analyst" }
                            department = if ($payload.department) { ([string]$payload.department).Trim() } else { "Cybersecurity Operations" }
                            phone = ""
                            password = [string]$payload.password
                            createdAt = $nowIso
                        }
                        $db.users = @($db.users) + @($user)
                        Write-Db $db
                        Send-Json $response 201 @{
                            ok = $true
                            user = @{ name = $user.name; email = $user.email; role = $user.role; department = $user.department; phone = $user.phone; lastLogin = $nowIso }
                        }
                    }
                }
            }
            elseif ($path -eq "/api/auth/login" -and $method -eq "POST") {
                $payload = Read-BodyJson $request
                $email = ([string]$payload.email).Trim().ToLowerInvariant()
                $password = [string]$payload.password
                $db = Read-Db
                $user = @($db.users) | Where-Object { ([string]$_.email).ToLowerInvariant() -eq $email } | Select-Object -First 1
                if ($null -eq $user) {
                    Send-Json $response 404 @{ ok = $false; error = "No account found with this email. Please click Create Account to register." }
                } elseif ($user.password -ne $password) {
                    Send-Json $response 401 @{ ok = $false; error = "Incorrect password. Please try again." }
                } else {
                    $nowIso = (Get-Date).ToUniversalTime().ToString("o")
                    Send-Json $response 200 @{
                        ok = $true
                        user = @{ name = $user.name; email = $user.email; role = $user.role; department = $user.department; phone = $user.phone; lastLogin = $nowIso }
                    }
                }
            }
            elseif ($path -eq "/api/auth/profile" -and $method -eq "PUT") {
                $payload = Read-BodyJson $request
                $email = ([string]$payload.email).Trim().ToLowerInvariant()
                $db = Read-Db
                $user = @($db.users) | Where-Object { ([string]$_.email).ToLowerInvariant() -eq $email } | Select-Object -First 1
                if ($null -ne $user) {
                    $user.name = ([string]$payload.name).Trim()
                    $user.role = ([string]$payload.role).Trim()
                    $user.department = ([string]$payload.department).Trim()
                    $user.phone = ([string]$payload.phone).Trim()
                    Write-Db $db
                }
                Send-Json $response 200 @{ ok = $true }
            }
            else {
                # Static file serving
                $relPath = $path.TrimStart('/')
                if ([string]::IsNullOrWhiteSpace($relPath)) { $relPath = "index.html" }
                $safeRel = $relPath.Replace('/', '\')
                $fullPath = [System.IO.Path]::GetFullPath((Join-Path $root $safeRel))
                $rootFull = [System.IO.Path]::GetFullPath($root)

                if (-not $fullPath.StartsWith($rootFull, [System.StringComparison]::OrdinalIgnoreCase) -or $safeRel.StartsWith("data\")) {
                    $response.StatusCode = 403
                    $bytes = [System.Text.Encoding]::UTF8.GetBytes("Forbidden")
                    $response.OutputStream.Write($bytes, 0, $bytes.Length)
                } elseif (Test-Path -Path $fullPath -PathType Leaf) {
                    $ext = [System.IO.Path]::GetExtension($fullPath).ToLowerInvariant()
                    $contentType = if ($mimeTypes.ContainsKey($ext)) { $mimeTypes[$ext] } else { "application/octet-stream" }
                    $response.ContentType = $contentType
                    $response.StatusCode = 200
                    $bytes = [System.IO.File]::ReadAllBytes($fullPath)
                    $response.ContentLength64 = $bytes.Length
                    $response.OutputStream.Write($bytes, 0, $bytes.Length)
                } else {
                    $response.StatusCode = 404
                    $bytes = [System.Text.Encoding]::UTF8.GetBytes("Not Found")
                    $response.OutputStream.Write($bytes, 0, $bytes.Length)
                }
            }
        } catch {
            Send-Json $response 500 @{ ok = $false; error = $_.Exception.Message }
        }
        $response.OutputStream.Close()
    }
} finally {
    $listener.Stop()
    $listener.Close()
}
