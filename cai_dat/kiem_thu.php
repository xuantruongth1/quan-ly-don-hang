<?php
declare(strict_types=1);
require dirname(__DIR__).'/ham_chung.php';
require dirname(__DIR__).'/xu_ly.php';
$_SESSION['user_id']=1; $_SESSION['last_active']=time();
function ok(bool $condition,string $name):void {if(!$condition){throw new RuntimeException($name);} echo "PASS $name\n";}
function rejects(callable $action,string $name):void{try{$action();}catch(DomainException $e){ok(true,$name);return;}throw new RuntimeException('Khong chan: '.$name);}
$max=(int)one('SELECT COALESCE(MAX(order_id),0) n FROM orders')['n'];
$stock=query('SELECT product_id,stock_quantity FROM products ORDER BY product_id')->fetchAll();
try{
    ok((int)one("SELECT COUNT(*) n FROM information_schema.tables WHERE table_schema=DATABASE()")['n']===6,'6 bang');
    ok((int)one('SELECT COUNT(*) n FROM products')['n']===40,'40 sach');
    $draft=['form_token'=>form_token(),'customer_id'=>1,'recipient_name'=>'Kiểm thử tiếng Việt: Đặng Ánh','recipient_phone'=>'0900000001','shipping_address'=>'Hà Nội','delivery_method'=>'delivery','carrier'=>'Tự giao','payment_method'=>'cod','discount_amount'=>'0','shipping_fee'=>'0','product_id'=>[1],'quantity'=>[2]];
    $id=save_order($draft,1);
    rejects(fn()=>save_order($draft,1),'chan gui lap form');
    ok(one('SELECT recipient_name FROM orders WHERE order_id=?',[$id])['recipient_name']===$draft['recipient_name'],'Unicode CSDL');
    $draft['order_id']=$id; $draft['version']=1; $draft['form_token']=form_token(); $draft['quantity']=[3];
    save_order($draft,1);
    ok((int)one('SELECT quantity FROM order_items WHERE order_id=?',[$id])['quantity']===3,'sua so luong');
    $draft['form_token']=form_token();
    rejects(fn()=>save_order($draft,1),'chan phien ban cu');
    $move=static function($to) use($id){change_status($id,$to,'Kiểm thử',1,['version'=>one('SELECT version FROM orders WHERE order_id=?',[$id])['version'],'received_confirmation'=>'1','loss_confirmation'=>'1']);};
    $before=(int)$stock[0]['stock_quantity']; $move('confirmed');
    ok((int)one('SELECT stock_quantity FROM products WHERE product_id=1')['stock_quantity']===$before-3,'xac nhan tru kho mot lan');
    rejects(fn()=>change_status($id,'confirmed','',1),'chan xac nhan lap');
    $move('cancelled');
    ok((int)one('SELECT stock_quantity FROM products WHERE product_id=1')['stock_quantity']===$before,'huy hoan kho');
    $draft['version']=one('SELECT version FROM orders WHERE order_id=?',[$id])['version']; $draft['form_token']=form_token();
    rejects(fn()=>save_order($draft,1),'chan sua don huy');
    $draft['order_id']=0; $draft['form_token']=form_token(); $id2=save_order($draft,1);
    $move2=static function($to) use($id2){change_status($id2,$to,'Kiểm thử',1,['version'=>one('SELECT version FROM orders WHERE order_id=?',[$id2])['version'],'received_confirmation'=>'1']);};
    rejects(fn()=>mark_paid($id2,1),'chan thu COD truoc giao');
    $move2('confirmed'); $move2('shipping'); $move2('completed');
    $total=(int)one('SELECT total_amount FROM orders WHERE order_id=?',[$id2])['total_amount'];
    mark_paid($id2,1,['version'=>one('SELECT version FROM orders WHERE order_id=?',[$id2])['version'],'actual_shipping_fee'=>1000,'cod_received_amount'=>$total-1000]);
    rejects(fn()=>mark_paid($id2,1),'chan thu tien lap');
    $draft['order_id']=$id2;$draft['version']=one('SELECT version FROM orders WHERE order_id=?',[$id2])['version'];$draft['form_token']=form_token();
    rejects(fn()=>save_order($draft,1),'chan sua don hoan thanh');
    ok((int)one('SELECT COUNT(*) n FROM orders WHERE items_total-discount_amount+shipping_fee<>total_amount')['n']===0,'tong tien nhat quan');
    $r=lay_du_lieu_bao_cao(['from'=>date('Y-m-d',strtotime('-7 days')),'to'=>date('Y-m-d')]);
    ok((int)$r['sales']['n']>0,'bao cao co du lieu');
    rejects(fn()=>lay_du_lieu_bao_cao(['from'=>'2026-02-31']),'chan ngay sai');
} catch(Throwable $e){fwrite(STDERR,$e->getMessage()."\n");$failed=true;}
finally{
    transaction(function() use($max,$stock){
        query('DELETE FROM order_status_history WHERE order_id>?',[$max]);
        query('DELETE FROM order_items WHERE order_id>?',[$max]);
        query('DELETE FROM orders WHERE order_id>?',[$max]);
        foreach($stock as $s){query('UPDATE products SET stock_quantity=? WHERE product_id=?',[$s['stock_quantity'],$s['product_id']]);}
    });
}
exit(isset($failed)?1:0);