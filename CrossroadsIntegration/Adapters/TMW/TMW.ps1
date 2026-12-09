function Get-CrossroadsTMWData {
  [CmdletBinding()]
  param(
    [Parameter(Mandatory)] [ValidateNotNullOrWhiteSpace()] [string]$BillTo,
    [string]$Division,
    [Nullable[datetime]]$From,
    [Nullable[datetime]]$Through,
    [string]$ConnectionString = $env:CONNECTION_STRING,
    [string[]]$SqlFile = @(
      (Join-Path $PSScriptRoot 'Get-Source.sql')
      (Join-Path $PSScriptRoot 'Get-Requests.sql')
    ),
    [ValidateSet('tank_id', 'bucket')] [string]$TankNumber = 'tank_id'
  )
  if ($null -ne $From -and $null -ne $Through -and $Through -le $From) { throw 'Through must be after From.' }
  # ValidateSet ignores case; the SQL compares exact text, so bind the canonical spelling
  $TankNumber = $TankNumber.ToLowerInvariant()
  $parameters = @{ BillTo = $BillTo; Division = if ($Division) { $Division } else { $null }; From = $From; Through = $Through; TankNumber = $TankNumber }
  foreach ($order in @(Get-CrossroadsSqlData -SqlFile $SqlFile -ConnectionString $ConnectionString -Parameters $parameters)) {
    foreach ($request in $order.requests) {
      $request.payload_json = ConvertTo-CompactJson $request.payload_json
    }
    $order
  }
}

function Receive-CrossroadsTMWData {
  [CmdletBinding()]
  param(
    [Parameter(Mandatory)] [ValidateNotNullOrWhiteSpace()] [string]$BillTo,
    [string]$Division,
    [Parameter(Mandatory)] [ValidateNotNullOrWhiteSpace()] [string]$BaseUrl,
    [Parameter(Mandatory)] [ValidateNotNullOrWhiteSpace()] [string]$Tenant,
    [Parameter(Mandatory)] [ValidateNotNullOrWhiteSpace()] [string]$DestinationTenant,
    [Nullable[datetime]]$From,
    [Nullable[datetime]]$Through,
    [string]$ConnectionString = $env:CONNECTION_STRING,
    [string[]]$SqlFile,
    [string]$CacheDir = (Join-Path $PWD 'cache'),
    [ValidateSet('tank_id', 'bucket')] [string]$TankNumber = 'tank_id'
  )
  $index = Initialize-Delivery $CacheDir
  $cursor = Get-CrossroadsDeliveryCursor $CacheDir
  if ($null -eq $From -and $null -ne $cursor) { $From = $cursor.AddMinutes(-5) }
  $source = @{ BillTo = $BillTo; Division = $Division; From = $From; Through = $Through; ConnectionString = $ConnectionString; TankNumber = $TankNumber }
  if ($SqlFile) { $source.SqlFile = $SqlFile }
  $orders = @(Get-CrossroadsTMWData @source)
  $staged = @(Add-Delivery $orders $BaseUrl $CacheDir $true $Tenant $DestinationTenant $index)
  if ($orders.Count -gt 0) {
    $null = Set-CrossroadsDeliveryCursor -Current $cursor -Rows $orders -CacheDir $CacheDir
  }
  foreach ($item in $staged.Where({$_.data.kind -eq 'hold'})) {
    [pscustomobject]@{ order_number = $item.data.order_number; kind = 'hold'; http = $null; state = 'rejected'; status = 'held'; error = $item.data.response.message }
  }
}
