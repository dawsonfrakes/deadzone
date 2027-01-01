// FREEPLAY, the server's half: a world of one's own on a server that the game
// itself starts on this PC. It is Training with nobody else in it, where the
// player asks for what is there. The page is in freeplay_menu.jai and its
// requests are commands of debug.jai.
FREE_BOTS :: 32; // the PC draws the game and runs the server at once
FREE_AHEAD :: 16.0; FREE_ROAM :: 35.0; // metres to where a bot appears, and how far it strays from there
FREE_ROUNDS :: 240;
free_on:bool;
// A gun comes loaded and with rounds, a bow with arrows.
free_gun :: (f:*Fighter,item:u32,to:u32=0)->bool {
    n:=gun_number(item); if !debug_item(item) || !n || !inventory_give(f,item,1,0,to=to) return false;
    if n<=CALIBERS { f.magazine[n-1]=gun_specs[n-1].capacity; if f.reserve[n-1]<FREE_ROUNDS f.reserve[n-1]=FREE_ROUNDS; }
    else if item>=50 && item<=52 { have:=inventory_count(f,55); if have<TRAINING_ARROWS inventory_stack(f,55,TRAINING_ARROWS); }
    return true;
}
// Everything but a gun, since the page hands those out.
free_arm :: (f:*Fighter) {
    for Stored_Item.[.{13,1},.{11,1},.{15,1},.{21,5},.{22,3}] if !inventory_give(f,it.item,it.condition,0) puts("The FREEPLAY loadout does not fit");
    f.notice=0;
}
free_give :: (f:*Fighter,item:u32,count:u32)->bool {
    if !debug_item(item) || !count || count>999 return false;
    if gun_number(item) return free_gun(f,item) || free_gun(f,item,TO_PACK);
    return inventory_give(f,item,count,0) || inventory_give(f,item,count,0,to=TO_PACK);
}
// What a bot carries, as free_packed in debug.jai puts it into one number.
free_equip :: (f:*Fighter,packed:u32) {
    life:=f.life; seed:=f.seed; inventory_spawn(f); f.life=life; f.seed=seed; f.hp=100;
    inventory_give(f,13,1,0); inventory_give(f,21,5,0); inventory_give(f,22,1,0);
    for gun:u32.[packed&255,(packed>>8)&255] { n:=gun_number(gun); if n && n<=CALIBERS free_gun(f,gun); }
    free_armor(f,(packed>>16)&3,(packed>>18)&3);
    f.holstered=!f.cells[0]; if f.cells[0] f.slot=f.cells[0]; f.switch_queue=0; f.switch_ticks=0; gun_drop_reload(f); f.notice=0;
}
free_armor :: (f:*Fighter,vest:u32,helmet:u32) {
    f.vest=0; f.helmet=0; if vest { f.vest=ifx vest==1 then cast(float)25 else 50; f.stash.vest_kind=ifx vest==1 then cast(u32)1 else 2; }
    if helmet { f.helmet=1; f.stash.head=ifx helmet==1 then cast(u32)11 else 42; }
}
// A clear place that way, in sight of the player and on the ground, else on the
// ground, else anywhere.
free_place :: (me:*Walker,yaw:float)->bool,float64,float64,float64 {
    bx,by,bz:float64; best:=0; eye:V3=.[me.x,me.ground+me.y+1.6,me.z];
    for i:0..11 {
        r:=cast(float)FREE_AHEAD*(1-0.2*cast(float)(i/3)); a:=yaw+0.2*(ifx i%3==1 then cast(float)1 else ifx i%3==2 then cast(float)-1 else 0);
        ok,px,y,pz:=round_place(me.x-r*car_sin(a),me.z-r*car_cos(a)); if !ok continue; mark:=1;
        if y<round_terrain(px,pz)+0.6 mark=2; if mark==2 && strike_clear(eye,.[cast(float)px,cast(float)y+1.3,cast(float)pz]) mark=3;
        if mark>best { best=mark; bx=px; by=y; bz=pz; if best==3 break; }
    }
    return best>0,bx,by,bz;
}
free_bot :: (id:u32,packed:u32,turn:float)->bool {
    if bot_players()>=FREE_BOTS return false; me:=*server_peers[id-1].player; yaw:=me.yaw+turn;
    for *q:server_peers if !q.session {
        k:=it_index; b:=*bots[k]; b.*=.{}; seed:=chance()|1;
        b.on=true; b.seed=seed; b.life=0xffffffff; b.manner=cast(Bot_Manner)((packed>>22)&3);
        b.skill=ifx (packed>>20)&3==0 then cast(float)1 else ifx (packed>>20)&3==1 then cast(float)0.45 else BOT_BEST;
        if !player_seat(q,-1) { b.on=false; return false; }
        bot_name(k,seed); free_equip(*q.fighter,packed);
        net_patch=server_patch(k); walk_body_count=0; p:=*q.player; ok,x,y,z:=free_place(me,yaw);
        if ok { p.x=cast(float)x; p.z=cast(float)z; p.ground=cast(float)y; p.y=0; p.vy=0; p.dx_error=0; p.dz_error=0; }
        p.yaw=vehicle_wrap(yaw+cast(float)3.1415927); b.yaw=p.yaw; b.land_x=p.x; b.land_z=p.z; return true;
    }
    return false;
}
// Several stand in a fan ahead.
free_crowd :: (id:u32,packed:u32,count:u32)->bool {
    if !count || count>10 return false; made:=0;
    for i:0..cast(int)count-1 if free_bot(id,packed,0.32*(cast(float)i-0.5*cast(float)(count-1))) made+=1;
    return made>0;
}
free_clear :: (kinds:u32) { // 1 the bots, 2 the dummies. Neither leaves a bag
    for *q:server_peers if q.session && ((kinds&1 && bots[it_index].on) || (kinds&2 && debug_dummy[it_index])) { q.fighter.hp=0; if bots[it_index].on bot_drop(it_index); else { debug_dummy[it_index]=0; leave_game(q); } }
}
// It walks about where it appeared and leaves loot and cars to the player, so
// that it keeps what it was given.
free_decide :: (k:int) {
    b:=*bots[k]; p:=*server_peers[k].player; b.tied=0;
    if b.goal!=.NONE && server_clock>b.goal_until bot_forget(b);
    if b.manner==.STAY || b.goal!=.NONE || server_clock<b.rest_until return;
    if bot_roll(b)<0.4 { b.rest_until=server_clock+90+cast(u32)(200*bot_roll(b)); b.turn_yaw=6.283*bot_roll(b); b.turn_until=server_clock+60; return; }
    a:=6.283*bot_roll(b); r:=FREE_ROAM*bot_roll(b); x:=b.land_x+r*car_cos(a); z:=b.land_z+r*car_sin(a); bot_aim_for(b,.PLACE,0,x,cast(float)round_terrain(x,z),z,3,60*40);
}
