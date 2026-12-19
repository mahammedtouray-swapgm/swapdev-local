<#
.SYNOPSIS
  Gets a local access token for any test user, straight from the local auth server.

.DESCRIPTION
  The real login flow checks a password/PIN in dfs-login-management and then asks the auth
  server for a token, passing the user's identity in the userData / userDataJson headers.
  This skips the password step and asks for the token directly. LOCAL STACK ONLY.

  Entity types (from wallet-core UserAuthentication):
    85 = consumer, 84/82/83 = agent / teller, 70/81 = admin, 92 = observer

.EXAMPLE
  $t = ./mint-token.ps1 -EntityId 85000000001 -EntityType 85
  Invoke-RestMethod http://localhost:8800/dfs-core/api/v1/kyc/getUserInfo -Headers @{ Authorization = "Bearer $t" }
#>
param(
    [Parameter(Mandatory)] [string] $EntityId,
    [Parameter(Mandatory)] [string] $EntityType,
    [string] $PermissionsJson = "{}",
    [string] $AuthUrl = "http://localhost:8082/dfs-authorization-server"
)

$basic = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes("apiClient:apiClientSecret"))
$userDataJson = "{""entityId"":""$EntityId"",""entityType"":""$EntityType"",""permissions"":$PermissionsJson}"

$response = Invoke-RestMethod -Method Post `
    -Uri "$AuthUrl/oauth/token?grant_type=password&username=authorizationServer&password=authorizationPassword" `
    -Headers @{ Authorization = "Basic $basic"; userData = $EntityId; userDataJson = $userDataJson }

$response.access_token
