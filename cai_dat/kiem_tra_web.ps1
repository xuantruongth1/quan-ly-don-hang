param([Parameter(Mandatory=$true)][string]$Url)
$ErrorActionPreference='Stop'
function Check($condition,$name){if(!$condition){throw $name};Write-Host "PASS $name"}
function GetPage($session,$page){
    try{return Invoke-WebRequest -UseBasicParsing -WebSession $session -Uri ($Url+'?'+$page) -TimeoutSec 15}
    catch{
        if($_.Exception.Response){return [pscustomobject]@{StatusCode=[int]$_.Exception.Response.StatusCode;Content=''}}
        throw
    }
}
function Token($html,$name){
    $m=[regex]::Match($html,'(?s)<input\b[^>]*\bname="'+$name+'"[^>]*\bvalue="([^"]*)"')
    if(!$m.Success){throw "Thieu token $name"}
    return [Net.WebUtility]::HtmlDecode($m.Groups[1].Value)
}
function SignIn($name){
    $s=[Microsoft.PowerShell.Commands.WebRequestSession]::new()
    $login=GetPage $s 'page=login'
    $body=@{action='login';username=$name;password='123';csrf=(Token $login.Content 'csrf')}
    $response=Invoke-WebRequest -UseBasicParsing -WebSession $s -Uri ($Url+'?page=login') -Method Post -Body $body -TimeoutSec 15
    Check ($response.Content -match 'name="action"') "dang nhap $name"
    return $s
}
$admin=SignIn 'admin'
foreach($page in @('dashboard','orders','customers','products','users','reports','profile','order_form','order&id=1','order_form&id=1','print&id=1')){
    $res=GetPage $admin ('page='+$page)
    Check ($res.StatusCode -eq 200 -and $res.Content -notmatch 'Chưa thể hoàn tất') "trang $page"
}
$res=GetPage $admin 'page=orders&q=DH&status=pending'
Check ($res.Content -match 'value="orders"') 'bo loc gui dung trang'
$res=GetPage $admin 'page=order_form&id=1'
Check ($res.Content -match '(?s)name="discount_amount"[^>]*value="0"') 'giam gia nguyen 0'
$csv=GetPage $admin ('page=report_csv&from='+ (Get-Date).AddDays(-7).ToString('yyyy-MM-dd')+'&to='+(Get-Date).ToString('yyyy-MM-dd'))
Check ($csv.StatusCode -eq 200) 'tai bao cao CSV'
$font=Invoke-WebRequest -UseBasicParsing -Uri (($Url -replace 'index.php$','')+'fonts/NotoSerif.ttf')
Check ($font.StatusCode -eq 200 -and $font.RawContentLength -gt 100000) 'font offline'
$staff=SignIn 'nhanvien'
$res=GetPage $staff 'page=users'
Check ($res.StatusCode -eq 403) 'chan nhan vien quan ly tai khoan'
$customer=SignIn 'khach'
foreach($page in @('cua_hang','gio_hang','don_cua_toi','don_khach&id=1')){
    $res=GetPage $customer ('page='+$page)
    Check ($res.StatusCode -eq 200) "khach $page"
}
$res=GetPage $customer 'page=orders'
Check ($res.StatusCode -eq 403) 'chan khach vao quan tri'
$res=GetPage $customer 'page=don_khach&id=2'
Check ($res.StatusCode -eq 404) 'chan khach xem don nguoi khac'
$res=GetPage $customer 'page=report_csv'
Check ($res.StatusCode -eq 403) 'chan khach tai bao cao'
$shop=GetPage $customer 'page=cua_hang'
$body=@{csrf=(Token $shop.Content 'csrf');action='them_gio';product_id='1';quantity='1'}
$res=Invoke-WebRequest -UseBasicParsing -WebSession $customer -Uri ($Url+'?page=cua_hang') -Method Post -Body $body
$cart=GetPage $customer 'page=gio_hang'
Check ($cart.Content -match 'name="form_token"') 'them vao gio'
$body=@{csrf=(Token $cart.Content 'csrf');action='dat_hang';form_token=(Token $cart.Content 'form_token');recipient_name='Đặng Ánh';recipient_phone='0900000001';shipping_address='Hà Nội';delivery_method='delivery';note='Kiểm tra luồng đặt hàng'}
$done=Invoke-WebRequest -UseBasicParsing -WebSession $customer -Uri ($Url+'?page=gio_hang') -Method Post -Body $body
Check ($done.Content -match 'Đặt hàng thành công') 'khach dat hang'
$cancel=@{csrf=(Token $done.Content 'csrf');action='huy_don_khach';id=(Token $done.Content 'id');version=(Token $done.Content 'version')}
$done=Invoke-WebRequest -UseBasicParsing -WebSession $customer -Uri ($Url+'?page=don_khach&id='+$cancel.id) -Method Post -Body $cancel
Check ($done.Content -match 'Đã hủy đơn hàng') 'khach huy don cua minh'
Write-Host 'HTTP CHECKS PASSED'