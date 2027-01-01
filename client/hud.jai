//
// What lies over the picture while one plays: health, ammunition, what the hands are at, and what Use would do
//

hud_health,hud_recovery,hud_condition,hud_fuel,hud_toxic: float; hud_life,hud_owner,hud_car: u32;   // what the bars show
hud_slot: u32=99; hud_slot_time: float64; hud_carried: [3] u32;
hit_until: float64; hit_head: bool;    // set by the sounds of a hit
HUD_SLIDE :: 8.0;                      // a second: half the way in 87 ms
hud_slide :: (shown:*float,target:float,part:float) { shown.*+=(target-shown.*)*part; if near_to(shown.*,target,0.01) shown.*=target; }
hud_car_left :: (car:*Vehicle_Frame)->float { return max(0,cast(float)(100000-cast(int)car.damage)/1000); }
hud_bars_step :: (f:*Fighter,id:u32,car:*Vehicle_Frame) {
    part:=1-exp(-HUD_SLIDE*delta); target:=f.hp; for f.effects target+=cast(float)((it+59)/60); if target>100 target=100;
    if hud_owner!=id || hud_life!=f.life { hud_owner=id; hud_life=f.life; hud_health=f.hp; hud_recovery=target; hud_car=0; hud_toxic=0; }
    else { hud_slide(*hud_health,f.hp,part); hud_slide(*hud_recovery,target,part); }
    if !car hud_car=0;
    else {
        left:=hud_car_left(car); fuel:=cast(float)(car.tank/100);
        if hud_car!=cast(u32)car.id { hud_car=cast(u32)car.id; hud_condition=left; hud_fuel=fuel; } else { hud_slide(*hud_condition,left,part); hud_slide(*hud_fuel,fuel,part); }
    }
    if net_id && net_round.active { level:=cast(float)net_round_players[net_id-1].gas*100/ROUND_GAS_LIMIT; if level==0 hud_toxic=0; else hud_slide(*hud_toxic,level,part); }
}
// One bar of the stack at the bottom, y up from its foot
hud_bar :: (name:string,percent:float,more:float,number:int,y:float,color:Vector4) {
    box(-190,y-15,380,30,faint(INK,0.72)); word(name,-180,y,15,FADED);
    box(-84,y-8,206,16,faint(CREAM,0.13)); part:=clamp(percent/100,0,1); far:=clamp(more/100,0,1);
    if far>part box(-84+206*part,y-8,206*(far-part),16,faint(color,0.38));
    box(-84,y-8,206*part,16,color); for i:1..3 box(-84+51.5*cast(float)i,y-8,1.5,16,faint(INK,0.6));
    word(tprint("%",number),182,y,24,CREAM,1);
}
hud_up :: (x:float)->int { n:=cast(int)x; if cast(float)n<x n+=1; return n; }
hud_foot: float;                       // how high the stack is now
hud_resources :: (f:*Fighter,car:*Vehicle_Frame,driving:bool) {
    ui_part(0.5,1); y:float= -30; round:*Round_Player; if net_id round=*net_round_players[net_id-1];
    color:=CREAM; if f.hp<35 color=RED; else if f.hp<65 color=ROAD;
    hud_bar("HEALTH",hud_health,hud_recovery,hp_shown(f.hp),y,color);
    x:float=214;
    if f.helmet { item_icon(f.stash.head,x,y,40,ifx f.helmet_hits>=3 then 0.5+0.5*sin(time*8) else 1.0); x+=42; }
    if f.vest>0 { most:float=25; if f.stash.vest_kind==2 most=50; part:=f.vest/most; item_icon(13+f.stash.vest_kind,x,y,40,ifx part<0.5 then 0.5+0.5*sin(time*8) else 1.0); box(x-16,y+19,32,3,faint(CREAM,0.2)); box(x-16,y+19,32*clamp(part,0,1),3,ifx part<0.5 then RED else GREEN); }
    if f.hp>0 {
        x= -214; wrap:u32; for i:0..3 if f.effects[i]>wrap wrap=f.effects[i];
        if f.effects[4] { item_icon(22,x,y,38); x-=40; } else if wrap { item_icon(21,x,y,38); x-=40; }
        if f.bleed { marks:=min(cast(int)f.bleed,3); w:=word_width("BLEEDING",16)+28+12*cast(float)marks; box(x+18-w,y-13,w,26,faint(RED,0.6+0.3*sin(time*6))); word("BLEEDING",x+28-w,y,16); for i:0..marks-1 spot(x+4-12*cast(float)i,y,7,CREAM); }
    }
    y-=34;
    if round && net_round.active && f.hp>0 && round.gas { level:=cast(int)round.gas*100/ROUND_GAS_LIMIT; hud_bar("TOXIC",hud_toxic,0,level,y,ifx level>50 then RED else ROAD); y-=34; }
    if round && net_round.active && round.chute { word("CANOPY OPEN",0,y,16,CREAM,0.5); y-=34; }
    else if car {
        left:=hud_car_left(car); fuel:=cast(float)(car.tank/100);
        hud_bar("CAR",hud_condition,0,hud_up(left),y,ifx left<35 then RED else BLUE); y-=34;
        hud_bar("FUEL",hud_fuel,0,hud_up(fuel),y,ifx fuel<15 then RED else ROAD); y-=34;
        if car.tank<=0 && !car.refuel_ticks { word("EMPTY TANK",0,y,18,ROAD,0.5); y-=34; }
        speed:=walk_abs(car.speed); word(tprint("%",cast(int)(speed*3.6+0.5)),330,-44,44,CREAM,1); word("km/h",336,-38,16,FADED);
    }
    n:=gun_number(f.slot);
    if !driving && !f.holstered && !f.frag_equipped && n && !gun_blade(n) {
        item_icon(gun_ammo_item(f,n),-62,y-14,48); loaded:=cast(int)f.magazine[n-1]; word(tprint("%",loaded),16,y-12,50,ifx loaded then CREAM else RED,1); word(tprint("/ %",gun_reserve(f,n)),26,y-5,26,FADED); y-=60;
    }
    hud_foot=y;
}
gun_ammo_item :: (f:*Fighter,n:u32)->u32 {
    if gun_bow(n) return 55+f.nock; item:=cast(int)gun_items[n-1];
    if item<=5 return cast(u32)item+5; return cast(u32)item+3;
}
hud_timer :: (elapsed:int,total:int,label:string) {
    ui_part(0.5,0.5); part:=clamp(cast(float)elapsed/cast(float)total,0,1);
    spot(0,0,92,faint(INK,0.5)); ring(0,0,46,5,faint(CREAM,0.2)); if part>0.01 ring(0,0,46,5,ROAD,0,6.283185*part);
    tenths:=hud_up(cast(float)(total-elapsed)/6); word(tprint("%.%",tenths/10,tenths%10),0,0,28,CREAM,0.5); w:=word_width(label,19)+28; box(-w*0.5,62,w,32,faint(INK,0.72)); word(label,0,78,19,CREAM,0.5);
}
hud_dot :: (wide:bool) {
    k:=max(1,screen.y/1080); ui_space(k,screen.x*0.5,screen.y*0.5);
    spot(0,0,4,.{0,0,0,0.6}); spot(0,0,2.5,CREAM);
    for i:0..3 { a:=1.570796*cast(float)i; x:=sin(a); y:=cos(a); w:=ifx i%2 then 7.0 else 2.0; h:=ifx i%2 then 2.0 else 7.0; box(x*11-w*0.5-1,y*11-h*0.5-1,w+2,h+2,.{0,0,0,0.35}); box(x*11-w*0.5,y*11-h*0.5,w,h,faint(CREAM,0.9)); }
    if wide ring(0,0,34,2,faint(CREAM,0.6));
}
hud_hit :: () {
    k:=max(1,screen.y/1080); ui_space(k,screen.x*0.5,screen.y*0.5); far:=ifx hit_head then 9 else 7;
    for i:3..far { d:=cast(float)i*1.6; spot(d,d,2.4,RED); spot(-d,d,2.4,RED); spot(d,-d,2.4,RED); spot(-d,-d,2.4,RED); }
    if hit_head ring(0,0,5,2.4,RED);
}
// Where it came from, for three seconds
hud_hurt :: (f:*Fighter) {
    ui_part(0.5,0.5);
    for h:f.hurt if h.left { a:= -(h.yaw-camera.yaw); fade:=clamp(cast(float)h.left/60,0,1); ring(0,0,210,6,faint(RED,fade*(0.35+0.55*h.power)),a-0.32,0.64); ring(0,0,217,4,faint(RED,fade*0.3),a-0.24,0.48); }
}
hud_banner :: (text:string,y:float,size:float,color:Vector4=CREAM) { ui_part(0.5,0.5); w:=word_width(text,size)+size*1.6; card(-w*0.5,y-size*0.9,w,size*1.8,0.8); word(text,0,y,size,color,0.5); }
hud_prompt :: (text:string) {
    ui_part(0.5,0.5); key:=key_for("USE"); a:=word_width(key,20)+18; b:=word_width(text,20); w:=a+b+30;
    box(-w*0.5,122,w,40,faint(INK,0.78)); box(-w*0.5+6,128,a,28,ROAD); word(key,-w*0.5+6+a*0.5,142,20,INK,0.5); word(text,-w*0.5+a+16,142,20);
    if hud_target_item item_icon(hud_target_item,-w*0.5-26,142,44);
}
hud_got :: () {
    if !net_round.active || !net_id || map_open return;
    round:=*net_round_players[net_id-1]; if (round.phase!=ROUND_FORT && round.phase!=ROUND_LIVE) || round.chute || round.place return;
    ui_part(0.5,0.5);
    for i:0..inv_got_count-1 {
        e:=*inv_got_list[i]; a:=min(1,cast(float)(e.time+2.1-time)*10); if a<=0 break; y:=190+36*cast(float)i;
        item_icon(e.item,160,y,32,a); word(inv_name(cast(int)e.item),182,y,18,faint(CREAM,a)); if e.count>1 word(tprint("%",e.count),138,y,18,faint(ROAD,a),1);
    }
}
hud_slots :: (f:*Fighter,seated:bool,aiming:bool) {
    selected:=cell_active(f); c:=f.cells;
    if selected!=hud_slot || c[0]!=hud_carried[0] || c[1]!=hud_carried[1] || c[2]!=hud_carried[2] { hud_slot=selected; hud_carried=c; hud_slot_time=time; }
    age:=cast(float)(time-hud_slot_time); if net_id && net_round.active && net_round_players[net_id-1].phase==ROUND_FORT age=1; // the gathering place keeps it up
    if age>=2.25 || seated || f.reload_ticks || f.heal_ticks || aiming return;
    fade:=clamp(min(age/0.125,(2.25-age)/0.125),0,1); ui_part(0.5,1); foot:=hud_foot-26+(1-fade)*40;
    for i:0..4 {
        x:= -168+84*cast(float)i; active:=(selected==cast(u32)i+1 && i<4) || (i==4 && selected==6); item:u32; if i<3 item=f.cells[i]; filled:=item!=0 || i>=3;
        box(x-38,foot-38,76,70,ifx filled then faint(PLATE,(ifx active then 1.0 else 0.7)*fade) else faint(INK,0.45*fade)); if active box(x-38,foot+29,76,3,faint(ROAD,fade)); if !filled continue;
        a:=fade*(ifx active then 1.0 else 0.55);
        if i==3 word("FISTS",x,foot-3,17,faint(CREAM,a),0.5); else if i==4 icon(ICON_BINOCULARS,x,foot-4,56,a); else item_icon(item,x,foot-6,60,a);
        word(key_for(ACTION_NAMES[cast(int)Action.SLOT_1+i]),x+32,foot-26,14,faint(ROAD,fade),1); if i>=3 continue;
        n:=gun_number(item);
        if !n word(tprint("%",inventory_count(f,item)),x-32,foot+20,15,faint(CREAM,a));
        else if !gun_blade(n) { rounds:=cast(int)f.magazine[n-1]; if f.cell_rounds[i]>=0 rounds=cast(int)f.cell_rounds[i]; spare:=gun_reserve(f,n); if gun_bow(n) && !active spare=gun_quiver(f); word(tprint("%/%",rounds,spare),x-32,foot+20,15,faint(CREAM,a)); }
    }
}
hud_target: string;                    // what Use would do, found once for each tick
hud_target_store: [80] u8;
hud_target_item,hud_target_id,hud_target_car: u32;
hud_aim_at :: (text:string) { hud_target.data=hud_target_store.data; hud_target.count=0; for text if it_index<hud_target_store.count { hud_target_store[it_index]=it; hud_target.count+=1; } }
hud_find_target :: (p:*Walker,f:*Fighter,seated:bool) {
    hud_target.count=0; hud_target_item=0; hud_target_id=0; hud_target_car=0;
    if f.hp<=0 || seated || p.roll return;
    id:=loot_aim(p);
    if id && (id<200000 || net_match.elimination) {
        item:u32; bag:=false;
        if id>=200000 { i:=cast(int)field_index[id-200000]-1; if i>=0 item=field_items[i]; }
        else for d:net_drops if d.id==id { item=net_drop_items[it_index]; bag=!item; break; }
        if bag { hud_aim_at("Open the bag"); return; }
        if item==SUPPLY_ITEM { hud_aim_at(ifx supply_opened(id) then "Open the supply crate" else "Search the supply crate"); return; }
        if item && item<60 { hud_target_item=item; hud_target_id=id; hud_aim_at(inv_name(cast(int)item)); return; }
    }
    c,slot:=vehicle_target(p);
    if c { hud_target_car=cast(u32)c.id; hud_aim_at(ifx slot<0 then "Turn it over" else "Get in"); return; }
    panel:=walk_door(p); if panel<0 return;
    i:=net_door_slot[panel]; open:=i && net_doors[i-1].open; hud_aim_at(ifx open then "Close the door" else "Open the door");
}
// Black around a round glass. The rows are as high as a pixel or two.
glass_draw :: (radius:float,apart:float) {
    ui_space(1,0,0); cx:=screen.x*0.5; cy:=screen.y*0.5; row:=max(1,floor(screen.y/540)); y:float=0; black:=Vector4.{0.01,0.01,0.01,1};
    while y<screen.y {
        d:=abs(y+row*0.5-cy); half:float; if d<radius half=sqrt(radius*radius-d*d);
        if half<=0 { box(0,y,screen.x,row,black); y+=row; continue; }
        box(0,y,cx-apart-half,row,black); box(cx+apart+half,y,screen.x-cx-apart-half,row,black); if apart>half box(cx-apart+half,y,2*(apart-half),row,black);
        y+=row;
    }
}
scope_draw :: () {
    r:=screen.y*0.46; glass_draw(r,0); ui_space(1,screen.x*0.5,screen.y*0.5); thin:=max(1,screen.y/1080); black:=Vector4.{0,0,0,0.9};
    box(-r,-thin*0.5,2*r,thin,black); box(-thin*0.5,-r,thin,2*r,black); thick:=thin*4;
    box(-r,-thick*0.5,r*0.62,thick,black); box(r*0.38,-thick*0.5,r*0.62,thick,black); box(-thick*0.5,r*0.38,thick,r*0.62,black);
    for i:1..5 { a:=r*0.06*cast(float)i; box(-a*1.0,-thin*3,thin,thin*6,black); box(a,-thin*3,thin,thin*6,black); box(-thin*3,a,thin*6,thin,black); }
    ring(0,0,r,thin*3,.{0.02,0.02,0.02,0.9});
}
glasses_draw :: () {
    r:=screen.y*0.44; glass_draw(r,r*0.62); ui_space(1,screen.x*0.5,screen.y*0.5); thin:=max(1,screen.y/1080); c:=Vector4.{0,0,0,0.6};
    box(-r*0.3,0,r*0.6,thin,c); for i:0..6 { x:=r*0.1*cast(float)(i-3); box(x,-thin*6,thin,thin*6,c); }
}

hud_draw :: () {
    p:=*view_self; f:=*net_combat; id:=net_id; car,seat:=vehicle_ride(id); riding:=seat!=0; shown:=car; if !riding shown=null;
    hud_bars_step(f,id,shown); inv_notice_tick();
    if scope_shown scope_draw(); else if glasses_raised() && p.zoom>0.6 glasses_draw();
    if hud_hidden return;
    if f.hp<=0 {
        if net_round.active && net_round_players[id-1].place return;
        hud_banner("ELIMINATED",-140,46,RED); if (!net_match.elimination || net_round.training) && f.dead_ticks>120 hud_banner(tprint("% to come back",key_for("USE")),-60,22); return;
    }
    hud_hurt(f); if time<hit_until hud_hit();
    hud_resources(f,shown,seat==1);
    if f.crate && f.crate_ticks { hud_timer(SUPPLY_ACCESS-cast(int)f.crate_ticks,SUPPLY_ACCESS,"Opening the crate"); return; }
    if f.work_left && !inv_open { total:=SHRED_TICKS; label:="Tearing up"; if f.work_recipe { total=CRAFT_TICKS; label="Making"; } hud_timer(total-cast(int)f.work_left,total,label); return; }
    said:=inv_notice(); if said.count && !inv_open hud_banner(said,-240,22);
    if time<hud_said_until hud_banner(hud_said,-180,20);
    if inv_open || map_open || net_watch return;
    hud_slots(f,riding,p.zoom>=0.1); hud_got();
    if f.heal_ticks {
        total:=180; label:="Field bandage"; if f.using_kit { total=300; label="First aid kit"; } if f.using_gel { total=60; label="Procoagulant"; }
        hud_timer(total-cast(int)f.heal_ticks,total,label); return;
    }
    if riding && car.refueler==id && car.refuel_ticks { hud_timer(180-cast(int)car.refuel_ticks,180,"Refueling"); return; }
    if seat==1 && car.hotwire { hud_timer(HOTWIRE_TICKS-cast(int)car.hotwire,HOTWIRE_TICKS,"Hotwiring"); return; }
    if hud_target.count hud_prompt(hud_target);
    if (riding && !car_can_fire(car.kind,cast(int)seat)) || f.reload_ticks || (f.glasses && p.zoom>0) || (eyes_shown && (f.aim || p.zoom>0)) return;
    hud_dot(eyes_shown && !f.holstered && f.slot==2);
}
