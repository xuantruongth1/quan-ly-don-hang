<?php
declare(strict_types=1);
require dirname(__DIR__) . '/ham_chung.php';
require dirname(__DIR__) . '/xu_ly.php';
try {
    $admin = new PDO('mysql:host=127.0.0.1;port=' . getenv('DB_PORT') . ';charset=utf8mb4', 'root', '', [PDO::ATTR_ERRMODE=>PDO::ERRMODE_EXCEPTION]);
    $exists = $admin->query("SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='order_manager'")->fetchColumn();
    $marker = dirname(__DIR__) . '/du_lieu_chay/khoi_tao.ok';
    if (is_file($marker)) {
        if ((int)$exists !== 6) { throw new RuntimeException('CSDL khong du 6 bang. Khong tu dong ghi de.'); }
        echo "CSDL san sang.\n"; exit(0);
    }
    if ((int)$exists !== 0) { throw new RuntimeException('Co CSDL chua hoan tat; khong tu dong ghi de. Xem log.'); }
    $admin->exec(file_get_contents(dirname(__DIR__) . '/co_so_du_lieu.sql'));
    $names = ['Dế Mèn Phiêu Lưu Ký','Mắt Biếc','Nhà Giả Kim','Tuổi Trẻ Đáng Giá Bao Nhiêu?','Đắc Nhân Tâm','Tôi Thấy Hoa Vàng Trên Cỏ Xanh','Cho Tôi Xin Một Vé Đi Tuổi Thơ','Cây Cam Ngọt Của Tôi','Hoàng Tử Bé','Không Gia Đình','Những Người Khốn Khổ','Ông Già Và Biển Cả','Hai Số Phận','Đi Tìm Lẽ Sống','Tư Duy Nhanh Và Chậm','Sapiens: Lược Sử Loài Người','Homo Deus','Lược Sử Thời Gian','Vũ Trụ','Bắt Trẻ Đồng Xanh','Kiêu Hãnh Và Định Kiến','Đồi Gió Hú','Jane Eyre','Cuốn Theo Chiều Gió','Chiến Binh Cầu Vồng','Bước Chậm Lại Giữa Thế Gian Vội Vã','Ikigai','Tâm Lý Học Về Tiền','Người Giàu Có Nhất Thành Babylon','Cha Giàu Cha Nghèo','Totto-chan Bên Cửa Sổ','Chuyện Con Mèo Dạy Hải Âu Bay','Kính Vạn Hoa','Búp Sen Xanh','Đất Rừng Phương Nam','Số Đỏ','Chí Phèo','Tắt Đèn','Truyện Kiều','Nhật Ký Trong Tù'];
    transaction(function() use ($names) {
        foreach (['Nguyễn Minh Anh','Trần Hoàng Nam','Lê Thu Hà','Phạm Đức Minh','Hoàng Ngọc Mai','Vũ Quang Huy','Đặng Phương Linh','Bùi Thanh Tùng','Đỗ Khánh Vy','Ngô Gia Bảo'] as $i=>$name) {
            query('INSERT INTO customers(full_name,phone,email,address) VALUES(?,?,?,?)',[$name,'09000000'.str_pad((string)($i+1),2,'0',STR_PAD_LEFT),'khach'.($i+1).'@example.com','Địa chỉ mẫu '.($i+1).', Hà Nội']);
        }
        foreach ([['admin','Quản trị viên','admin',null],['nhanvien','Nhân viên nhà sách','staff',null],['khach','Nguyễn Minh Anh','customer',1]] as $user) {
            query('INSERT INTO users(username,password_hash,full_name,role,customer_id) VALUES(?,?,?,?,?)',[$user[0],password_hash('123',PASSWORD_DEFAULT),$user[1],$user[2],$user[3]]);
        }
        foreach ($names as $i=>$name) {
            query('INSERT INTO products(sku,product_name,price,stock_quantity,description) VALUES(?,?,?,?,?)',[ma_dinh_danh('SP',$i+1),$name,45000+($i%15)*10000,$i===38?3:($i===39?0:40),'Sách trong danh mục nhà sách; dữ liệu phục vụ bài thi.']);
        }
    });
    $_SESSION['user_id']=1; $_SESSION['last_active']=time();
    $statuses=['pending','confirmed','shipping','completed','completed','cancelled','delivery_failed','returning','returned','lost'];
    for($i=0;$i<30;$i++){
        $target=$statuses[$i%10];
        $token=form_token();
        $id=save_order(['form_token'=>$token,'customer_id'=>($i%10)+1,'recipient_name'=>one('SELECT full_name FROM customers WHERE customer_id=?',[($i%10)+1])['full_name'],'recipient_phone'=>'09000000'.str_pad((string)(($i%10)+1),2,'0',STR_PAD_LEFT),'shipping_address'=>'Địa chỉ mẫu '.(($i%10)+1).', Hà Nội','delivery_method'=>'delivery','carrier'=>'Tự giao','payment_method'=>'cod','discount_amount'=>'0','shipping_fee'=>'30000','product_id'=>[($i%30)+1,(($i+5)%30)+1],'quantity'=>[1,2]],1);
        $move=static function($to) use($id){change_status($id,$to,'Tình huống mẫu phục vụ bài thi',1,['version'=>one('SELECT version FROM orders WHERE order_id=?',[$id])['version'],'received_confirmation'=>'1','loss_confirmation'=>'1']);};
        if($target==='cancelled'){$move('cancelled');}
        elseif($target!=='pending'){
            $move('confirmed');
            if($target!=='confirmed'){
                $move('shipping');
                if($target==='completed'){$move('completed'); if($i%2===0){mark_paid($id,1,['version'=>one('SELECT version FROM orders WHERE order_id=?',[$id])['version'],'actual_shipping_fee'=>'10000','cod_received_amount'=>(string)((int)one('SELECT total_amount FROM orders WHERE order_id=?',[$id])['total_amount']-10000)]);}}
                elseif($target!=='shipping'){
                    $move('delivery_failed');
                    if(in_array($target,['returning','returned','lost'],true)){$move('returning');}
                    if($target==='lost'){$move('lost');}
                    if($target==='returned'){
                        $qty=[]; foreach(query('SELECT * FROM order_items WHERE order_id=?',[$id]) as $item){$qty[$item['order_item_id']]=$item['quantity'];}
                        receive_return($id,['reason'=>'Đã kiểm đủ sách mẫu','received_confirmation'=>'1','version'=>one('SELECT version FROM orders WHERE order_id=?',[$id])['version'],'received_quantity'=>$qty,'restocked_quantity'=>$qty],1);
                    }
                }
            }
        }
        $date=date('Y-m-d',strtotime('-'.(6-($i%7)).' days'));
        query('UPDATE orders SET created_at=?,updated_at=?,expected_delivery_date=?,shipped_at=IF(shipped_at IS NULL,NULL,?),delivered_at=IF(delivered_at IS NULL,NULL,?),completed_at=IF(completed_at IS NULL,NULL,?),paid_at=IF(paid_at IS NULL,NULL,?),returned_at=IF(returned_at IS NULL,NULL,?),lost_at=IF(lost_at IS NULL,NULL,?) WHERE order_id=?',[$date.' 08:00:00',$date.' 12:00:00',$date,$date.' 09:00:00',$date.' 10:00:00',$date.' 10:00:00',$date.' 11:00:00',$date.' 11:00:00',$date.' 11:00:00',$id]);
        foreach(query('SELECT history_id FROM order_status_history WHERE order_id=? ORDER BY history_id',[$id]) as $index=>$h){query('UPDATE order_status_history SET created_at=? WHERE history_id=?',[$date.' '.sprintf('%02d:00:00',8+$index),$h['history_id']]);}
    }
    file_put_contents($marker,"6 tables; 40 books; 30 orders; generated ".date('c'));
    echo "Da tao 6 bang, 40 sach, 30 don trong 7 ngay gan nhat.\n";
} catch(Throwable $e){fwrite(STDERR,$e->getMessage()."\n"); exit(1);}