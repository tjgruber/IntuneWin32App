# Replace the transport inside the imported module. No fall-through to real HTTP.
function Start-GraphTest {
    $path = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'IntuneWin32App.psd1'
    $module = Import-Module -Name $path -PassThru -Force -ErrorAction Stop
    & $module {
        $script:SavedGraphVariables = @{}
        foreach ($name in 'AuthenticationHeader', 'AccessToken', 'AccessTokenTenantID') {
            $script:SavedGraphVariables[$name] = Get-Variable -Name $name -Scope Global -ErrorAction SilentlyContinue
            if ($null -ne $script:SavedGraphVariables[$name]) {
                $script:SavedGraphVariables[$name] = @{ Value = $script:SavedGraphVariables[$name].Value }
            }
        }

        function script:Test-AccessToken { return $script:GraphTest.TokenValid }
        function script:Start-Sleep {
            param($Seconds, $Milliseconds)
            $script:GraphTest.Sleeps.Add($Seconds + $Milliseconds / 1000)
        }
        function script:Invoke-RestMethod {
            [CmdletBinding()]
            param(
                $Uri, $Method, $Headers, $Body, $ContentType, $MaximumRedirection, $MaximumRetryCount,
                $TimeoutSec, $OperationTimeoutSeconds, [switch]$SkipHttpErrorCheck, [switch]$UseBasicParsing
            )
            $request = [pscustomobject]@{
                Method  = [string]$Method
                Uri     = [string]$Uri
                Headers = $Headers
                MaxRetries = $MaximumRetryCount
                MaxRedirects = $MaximumRedirection
                Body    = $Body
                Options = @{} + $PSBoundParameters
            }
            $state = $script:GraphTest
            $state.Requests.Add($request)
            if ($state.Responses.Count -eq 0) { throw "Unexpected $Method $Uri" }
            $response = $state.Responses.Dequeue()
            if ($response -is [scriptblock]) { $response = & $response $request $state }
            if ($response -is [Exception]) { throw $response }
            # Strict Graph requests need HTTP status even when the body is empty.
            # Blob transfers and default calls keep their own response shapes.
            if ($MyInvocation.InvocationName -eq 'Invoke-WebRequest' -and ([uri]$Uri).Host -eq 'graph.microsoft.com') {
                if ($response.PSObject.TypeNames -contains 'GraphTest.HttpResponse') { return $response }
                if ($null -eq $response -or ($response -is [string] -and $response.Length -eq 0)) {
                    return [pscustomobject]@{ StatusCode = 204; Content = '' }
                }
                return [pscustomobject]@{
                    StatusCode = 200
                    Content    = ConvertTo-Json -InputObject $response -Depth 30 -Compress
                }
            }
            return $response
        }
        Set-Alias -Name Invoke-WebRequest -Value Invoke-RestMethod -Scope Script
    }
    return $module
}

function Reset-GraphTest {
    param($Module)
    & $Module {
        $global:AuthenticationHeader = @{ Authorization = 'Bearer example' }
        $global:AccessTokenTenantID = 'example.invalid'
        $global:AccessToken = [pscustomobject]@{
            ExpiresOn = [DateTimeOffset]::UtcNow.AddHours(1)
            client_id = 'example'
        }
        $script:GraphTest = @{
            Requests   = [System.Collections.Generic.List[object]]::new()
            Responses  = [System.Collections.Generic.Queue[object]]::new()
            Sleeps     = [System.Collections.Generic.List[double]]::new()
            TokenValid = $true
            Effects    = 0
        }
        return $script:GraphTest
    }
}

function Stop-GraphTest {
    param($Module)
    & $Module {
        foreach ($name in $script:SavedGraphVariables.Keys) {
            $saved = $script:SavedGraphVariables[$name]
            if ($null -eq $saved) {
                Remove-Variable -Name $name -Scope Global -ErrorAction SilentlyContinue
            }
            else {
                Set-Variable -Name $name -Scope Global -Value $saved.Value
            }
        }
    }
    Remove-Module -ModuleInfo $Module
}

function New-GraphTestResponse {
    param($Status, $Content = '', $Headers = @{})
    return [pscustomobject]@{
        PSTypeName = 'GraphTest.HttpResponse'
        StatusCode = $Status
        Content    = $Content
        Headers    = $Headers
    }
}

function New-GraphTestFailure {
    param([int]$Status, $Headers = @{})
    $exception = [System.Exception]::new("Simulated HTTP $Status")
    $response = [pscustomobject]@{ StatusCode = [Enum]::ToObject([System.Net.HttpStatusCode], $Status); Headers = $Headers }
    $response | Add-Member -MemberType ScriptMethod -Name GetResponseStream -Value {
        $json = '{"error":{"code":"Example","message":"Simulated failure"}}'
        return [System.IO.MemoryStream]::new([Text.Encoding]::UTF8.GetBytes($json))
    }
    $exception | Add-Member -NotePropertyName Response -NotePropertyValue $response
    return $exception
}
