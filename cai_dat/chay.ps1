param([switch]$KhongMoTrinhDuyet, [switch]$TuKiemTra)
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
Set-Location -LiteralPath $root
if (![Environment]::Is64BitOperatingSystem) { throw 'Can Windows 10/11 64-bit.' }
$run=Join-Path $root 'du_lieu_chay'
New-Item -ItemType Directory -Force -Path $run | Out-Null
$lock=$null; $dbProcess=$null; $webProcess=$null; $exitCode=0; $mappedDrive=$null; $releaseDrive=$true
function FreePort {
    $listener=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,0)
    $listener.Start(); $port=$listener.LocalEndpoint.Port; $listener.Stop()
    return $port
}
function WaitPort($port,$process,$seconds) {
    for($i=0;$i -lt $seconds*4;$i++){
        if($process.HasExited){throw "Tien trinh dung som. Xem log trong du_lieu_chay."}
        $client=[Net.Sockets.TcpClient]::new()
        try{$client.Connect('127.0.0.1',$port); return} catch{} finally{$client.Dispose()}
        Start-Sleep -Milliseconds 250
    }
    throw "Khong khoi dong duoc cong $port. Xem log."
}
try {
    try{$lock=[IO.File]::Open((Join-Path $run 'dang_chay.lock'),'OpenOrCreate','ReadWrite','None')}
    catch{
        if(Test-Path "$run/dia_chi.txt"){
            $existing=[IO.File]::ReadAllText("$run/dia_chi.txt")
            if($existing -match '^http://127\.0\.0\.1:\d+/index\.php$'){
                if(!$KhongMoTrinhDuyet){Start-Process $existing}
            }
        }
        Write-Host 'Web dang chay. Su dung cua so CHAY_WEB da mo.'
        exit 0
    }
    # Give legacy MariaDB tools an ASCII path even if the project path is Vietnamese.
    foreach($letter in @('Z','Y','X','W','V','U','T','S','R','Q','P')){
        $candidate=$letter+':'
        if(!(Test-Path ($candidate+'\')) -and !(Get-PSDrive -Name $letter -ErrorAction SilentlyContinue)){
            & subst.exe $candidate $root
            if($LASTEXITCODE -eq 0){$mappedDrive=$candidate; break}
        }
    }
    if(!$mappedDrive){throw 'Can mot ky tu o dia trong P..Z de tao duong dan tam.'}
    $root=$mappedDrive+'\'
    $run=Join-Path $root 'du_lieu_chay'
    $setup=Join-Path $root 'cai_dat'
    Set-Location -LiteralPath $root
    $archive=Join-Path $root 'bo_chay.zip'
    if(!(Test-Path "$run/giai_nen.ok")){
        Write-Host 'Dang giai nen bo chay (chi lan dau)...'
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $zip = [IO.Compression.ZipFile]::OpenRead($archive)
        try {
            $prefix = [IO.Path]::GetFullPath((Join-Path $root 'bo_chay')) + '\'
            foreach ($entry in $zip.Entries) {
                $target = [IO.Path]::GetFullPath((Join-Path $root $entry.FullName))
                if (!$target.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)) { throw 'Duong dan ZIP khong hop le.' }
                if (!$entry.Name) { continue }
                [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target)) | Out-Null
                [IO.Compression.ZipFileExtensions]::ExtractToFile($entry,$target,$true)
            }
        } finally { $zip.Dispose() }
    }
    $manifest=Get-Content -Raw -LiteralPath "$setup/kiem_tra.json" | ConvertFrom-Json
    foreach($entry in $manifest){
        $path=Join-Path $root $entry.file
        if(!(Test-Path -LiteralPath $path) -or (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $entry.sha256){
            throw "Tep thieu/hong: $($entry.file). Hay clone/tai lai tron bo."
        }
    }
    [IO.File]::WriteAllText("$run/giai_nen.ok","OK")
    $php=Join-Path $root 'bo_chay/php/php.exe'
    $mysql=Join-Path $root 'bo_chay/mysql'
    $data=Join-Path $run 'mysql'
    $session=Join-Path $run 'sessions'
    New-Item -ItemType Directory -Force -Path $session | Out-Null
    $env:TEMP=$run; $env:TMP=$run
    $dbPort=FreePort
    if(!(Test-Path "$data/mysql/user.frm")){
        if(Test-Path "$run/khoi_tao.ok"){throw 'Tep CSDL bi thieu; khong tu dong xoa hay tao de len du lieu.'}
        if(Test-Path $data){throw 'Khoi tao CSDL truoc chua xong. Xem log; giu du lieu de kiem tra.'}
        Write-Host 'Dang tao CSDL rieng, khong can XAMPP/quyen admin...'
        & "$mysql/bin/mysql_install_db.exe" "--datadir=$data" "--port=$dbPort" *> "$run/tao_mysql.log"
        if($LASTEXITCODE -ne 0){throw 'Khoi tao MariaDB that bai; xem tao_mysql.log.'}
    }
    $ini=Join-Path $run 'mysql.ini'
    $config=@"
[mysqld]
basedir=$($mysql.Replace('\','/'))
datadir=$($data.Replace('\','/'))
port=$dbPort
bind-address=127.0.0.1
character-set-server=utf8mb4
collation-server=utf8mb4_unicode_ci
skip-name-resolve
max_allowed_packet=32M
innodb_buffer_pool_size=32M
"@
    [IO.File]::WriteAllText($ini,$config,[Text.UTF8Encoding]::new($false))
    $dbProcess=Start-Process -FilePath "$mysql/bin/mysqld.exe" -ArgumentList @("--defaults-file=`"$ini`"",'--standalone','--console') -PassThru -WindowStyle Hidden -RedirectStandardOutput "$run/mysql.log" -RedirectStandardError "$run/mysql-loi.log"
    WaitPort $dbPort $dbProcess 45
    $env:DB_HOST='127.0.0.1'; $env:DB_PORT="$dbPort"; $env:DB_NAME='order_manager'; $env:DB_USER='root'; $env:DB_PASS=''
    $phpArgs=@('-c',"$setup/php.ini",'-d',"extension_dir=$root/bo_chay/php/ext",'-d',"session.save_path=$session",'-d',"error_log=$run/php-loi.log")
    & $php @phpArgs "$setup/chuan_bi.php"
    if($LASTEXITCODE -ne 0){throw 'Kiem tra/tao du lieu that bai. Xem php-loi.log.'}
    if($TuKiemTra){
        & $php @phpArgs "$setup/kiem_thu.php"
        if($LASTEXITCODE -ne 0){throw 'Kiem thu nghiep vu that bai.'}
    }
    $webPort=FreePort
    $cli=@('-c',"`"$setup/php.ini`"",'-d',"`"extension_dir=$root/bo_chay/php/ext`"",'-d',"`"session.save_path=$session`"",'-d',"`"error_log=$run/php-loi.log`"",'-S',"127.0.0.1:$webPort",'-t',"`"$root/public`"")
    $webProcess=Start-Process -FilePath $php -ArgumentList $cli -PassThru -WindowStyle Hidden -RedirectStandardOutput "$run/web.log" -RedirectStandardError "$run/web-loi.log"
    WaitPort $webPort $webProcess 15
    $url="http://127.0.0.1:$webPort/index.php"
    $response=Invoke-WebRequest -UseBasicParsing -Uri ($url+'?page=login') -TimeoutSec 15
    if($response.StatusCode -ne 200 -or $response.Content -notmatch 'name="username"'){throw 'Trang dang nhap chua hoat dong dung.'}
    [IO.File]::WriteAllText("$run/dia_chi.txt",$url)
    Write-Host "WEB DA SAN SANG: $url" -ForegroundColor Green
    Write-Host 'Tai khoan: admin / 123 ; nhanvien / 123 ; khach / 123'
    Write-Host 'Giu cua so nay trong khi demo. Bam Enter de tat web an toan.'
    if(!$KhongMoTrinhDuyet){Start-Process $url}
    if($TuKiemTra){ & "$setup/kiem_tra_web.ps1" -Url $url } else { [void](Read-Host) }
} catch {
    $exitCode=1
    Write-Host ("LOI: "+$_.Exception.Message) -ForegroundColor Red
    $_ | Out-String | Add-Content -LiteralPath "$run/khoi_dong-loi.log" -Encoding UTF8
} finally {
    if($webProcess -and !$webProcess.HasExited){Stop-Process -Id $webProcess.Id -ErrorAction SilentlyContinue}
    if($dbProcess -and !$dbProcess.HasExited){
        & "$mysql/bin/mysqladmin.exe" --no-defaults --protocol=tcp --host=127.0.0.1 "--port=$dbPort" --user=root shutdown *> "$run/tat_mysql.log"
        if(!$dbProcess.WaitForExit(20000)){$releaseDrive=$false;Write-Host 'MariaDB chua tat xong; khong di chuyen thu muc luc nay.'}
    }
    if($lock){$lock.Dispose()}
    if($mappedDrive -and $releaseDrive){Set-Location -LiteralPath ([IO.Path]::GetTempPath()); & subst.exe $mappedDrive /D}
}
exit $exitCode