# runs the bundled TMW source SQL against a minimal TMW schema, where each tank's forecast bucket
# differs from its tank id, and checks which number names the tank on a completed drop
function Test-SqlTankNumber([string]$ConnectionString) {
  $setup = @'
create database tank_number_test;
'@
  $schema = @'
create table orderheader (ord_hdrnumber int, ord_billto varchar(8), ord_revtype1 varchar(6), ord_status varchar(6), ord_bookdate datetime, last_updatedate datetime);
create table stops (stp_number int, ord_hdrnumber int, stp_event varchar(6), stp_sequence int, cmp_id varchar(8), stp_status varchar(6),
  stp_schdtearliest datetime, stp_schdtlatest datetime, stp_arrivaldate datetime, stp_departuredate datetime, last_updatedate datetime, last_updatedatedepart datetime);
create table company (cmp_id varchar(8), cmp_name varchar(100), cmp_state varchar(6));
create table commodity (cmd_code varchar(8), cmd_class varchar(8));
create table freightdetail (fgt_number int, stp_number int, cmd_code varchar(8), fgt_description varchar(60), fgt_supplier varchar(8), fgt_shipper varchar(8),
  fgt_quantity float, fgt_volume2 float, fgt_weight float, fgt_parentcmd_fgt_number int,
  fgt_deliverytank1 float, fgt_deliverytank2 float, fgt_deliverytank3 float, fgt_deliverytank4 float, fgt_deliverytank5 float,
  fgt_deliverytank6 float, fgt_deliverytank7 float, fgt_deliverytank8 float, fgt_deliverytank9 float, fgt_deliverytank10 float);
create table referencenumber (ord_hdrnumber int, ref_tablekey int, ref_table varchar(18), ref_type varchar(6), ref_number varchar(30), ref_sequence int);
create table company_tankdetail (cmp_id varchar(8), cmp_tank_id int, forecast_bucket int, cmd_code varchar(8), activecommoditycode varchar(8), validcommoditylist varchar(100));

insert orderheader values (1, 'BILL', 'DIV', 'CMP', '2026-01-01T08:00:00', '2026-01-01T12:00:00');
insert stops values
  (10, 1, 'LLD', 1, 'TERM', 'DNE', null, null, '2026-01-01T09:00:00', '2026-01-01T09:30:00', '2026-01-01T12:00:00', '2026-01-01T12:00:00'),
  (11, 1, 'LUL', 2, 'SITE', 'DNE', '2026-01-01T10:00:00', '2026-01-01T14:00:00', '2026-01-01T10:30:00', '2026-01-01T11:00:00', '2026-01-01T12:00:00', '2026-01-01T12:00:00');
insert company values ('SITE', 'Site', 'TX'), ('TERM', 'Terminal', 'TX'), ('SUP', 'Supplier', 'TX');
insert commodity values ('101', '100');
insert freightdetail values (100, 11, '101', 'Gasoline', 'SUP', 'TERM', 8000, 7900, 0, null, null, 5000, 2900, null, null, null, null, null, null, null);
insert referencenumber values (1, 100, 'freightdetail', 'bol', 'B1', 1);
-- bucket 2 is tank 3 and bucket 3 is tank 2
insert company_tankdetail values ('SITE', 1, 1, '101', '101', '101'), ('SITE', 3, 2, '101', '101', '101'), ('SITE', 2, 3, '101', '101', '101');
'@
  $master = [Data.SqlClient.SqlConnection]::new($ConnectionString)
  try {
    $master.Open()
    $command = $master.CreateCommand(); $command.CommandText = $setup; $null = $command.ExecuteNonQuery()
    $master.ChangeDatabase('tank_number_test')
    $command = $master.CreateCommand(); $command.CommandText = $schema; $null = $command.ExecuteNonQuery()
  }
  finally { $master.Dispose() }
  $test = $ConnectionString -replace 'Database=master', 'Database=tank_number_test'
  $read = @{ BillTo = 'BILL'; Division = 'DIV'; From = '2026-01-01'; Through = '2026-01-02'; ConnectionString = $test }
  $expected = @{ tank_id = '2:2900,3:5000'; bucket = '2:5000,3:2900' }
  foreach ($choice in 'tank_id', 'bucket') {
    $order = @(Get-CrossroadsTMWData @read -TankNumber $choice)
    if ($order.Count -ne 1) { throw "Tank number $($choice): expected one order, got $($order.Count)." }
    $drop = @($order[0].requests.Where({ $_.kind -eq 'save_drop' }))
    if ($drop.Count -ne 1) { throw "Tank number $($choice): expected one drop, got $($drop.Count). Hold: $($order[0].hold)" }
    $details = (ConvertFrom-Json $drop[0].payload_json -Depth 64).details
    $actual = @($details | Sort-Object { $_.tank.tank_id } | ForEach-Object { "$($_.tank.tank_id):$([double]$_.quantity)" }) -join ','
    if ($actual -cne $expected[$choice]) { throw "Tank number $($choice): expected $($expected[$choice]), got $actual." }
  }
  [pscustomobject]@{ tank_number_default = $expected.tank_id; tank_number_bucket = $expected.bucket } | Format-List
}
