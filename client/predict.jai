//
// Oneself, ahead of the server
//
net_player,net_player_authority:Walker;
net_remotes:[NET_SLOTS]Walker;
net_remote_ids:[NET_SLOTS]u32;
net_remote_count:int;
net_history:[NET_WINDOW]Motion_Input;
net_extra:[NET_WINDOW]u32;
net_connected:bool;
net_actions:Game_Actions;
net_vehicle_input:Vehicle_Action;
net_combat:Fighter;
net_remote_combat:[NET_SLOTS]Fighter;
net_client_patch:Walk_Patch;
net_coast_patch:Walk_Patch;
net_rise:float;
net_watch:bool;         // following somebody. net_id names them and nothing is predicted
net_own_life:u32;
net_watch_turn:u32;
net_id,net_received_tick:u32;
net_predict :: (i:int) {
    net_predict_player(i);
    if net_id && !net_match.finished net_coast();
}
net_coast :: () {
    car,seat:=vehicle_ride(net_id);
    if !seat {
        car=net_vehicle;
        if cast(u32)car.bailed!=net_id || net_combat.hp<=0 || walk_abs(car.speed)<0.1 ||
           car_square(net_player.x-car.x)+car_square(net_player.z-car.z)>64*64 return;
    }
    if car.occupants[0] || !vehicle_moving(car) return;
    net_patch=*net_client_patch;
    if !walk_covers(net_patch,car.x,car.z,car.y) net_patch=*net_coast_patch;
    vehicle_coast(car);
    net_patch=*net_client_patch;
    if seat vehicle_locate(*net_player,car,seat);
}
net_predict_player :: (i:int) {
    a,v:=net_unpack(net_extra[i]);
    if net_match.finished return;
    fighter_clock(*net_combat);
    if ((net_extra[i]>>23)&255)!=(net_combat.life&255) return;
    if net_combat.hp<=0 return;
    m:=net_history[i];
    walk_body_count=0;
    for k:0..net_remote_count-1
        if net_remote_combat[k].hp>0 && !vehicle_seated(net_remote_ids[k]) walk_body_near(*net_player,*net_remotes[k],vehicle_body_reach(net_id));
    if round_command(net_id,*net_player,*net_combat,*m,*a,*v) { ward_step(net_id,*net_combat,net_items[i]); return; }
    emote_step(net_id,*net_player,*net_combat,net_items[i],m,*a,*v);
    inventory_step(net_id,*net_player,*net_combat,net_items[i],m,*a,*v);
    if !vehicle_seated(net_id) && fighter_throw(*net_combat,*net_player,a) {
        walk:=m; walk.prone=false; walk.yaw+=net_combat.drift;
        net_step(*net_player,walk); return;
    }
    if net_id && vehicle_step(net_id,m,v,*net_player,*net_combat,a) {
        return;
    }
    net_act(*net_player,*net_combat,m,a);
    // Climb, scope sway and limits belong to the mouse from here on.
    if bag_fresh net_rise=net_player.pitch-m.pitch;
}
