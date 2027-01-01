//
// The pages and lists of a match: the map, who is left, who fell, the gas, the results, and the wheel of emotes
//

map_open,hud_hidden,wheel_open: bool;
map_picture: s32;
map_zoom:=1.0; map_u,map_v: float;     // the corner that is shown
map_left,map_top,map_size: float;      // on the screen
map_place :: (x:float,z:float)->float,float { return 0.5+(x-112)/8192,0.5+(z+246)/8192; }   // north, which is -z, is up
map_bound :: () { map_zoom=clamp(map_zoom,1,8); edge:=1-1/map_zoom; map_u=clamp(map_u,0,edge); map_v=clamp(map_v,0,edge); }

// Everything that needs the mouse or a key of its own, once for each picture
pages_input :: () {
    escape:=key_pressed("Escape"); k:=1/ui_fit(); x:=mouse.position.x; y:=mouse.position.y;
    if results_shown() { inv_open=false; map_open=false; if result_time>=1 && action_pressed(.JUMP) && watch_allowed() && !net_item.op { net_item=.{}; net_item.op=SPECTATE_OP; ui_play(.SELECT); } return; }
    if action_pressed(.MAP) { if inv_open inv_close(); map_open=!map_open; map_zoom=1; map_bound(); ui_play(.MENU); }
    if map_open {
        if escape || action_pressed(.INVENTORY) || net_combat.hp<=0 { map_open=false; ui_play(.CLOSE); return; }
        if mouse.wheel!=0 && map_size>0 {
            a:=clamp((x-map_left)/map_size,0,1); b:=clamp((y-map_top)/map_size,0,1); u:=map_u+a/map_zoom; v:=map_v+b/map_zoom;
            map_zoom*=ifx mouse.wheel>0 then 1.25 else 0.8; map_bound(); map_u=u-a/map_zoom; map_v=v-b/map_zoom; map_bound();
        }
        if action_down(.FIRE) && map_size>0 { map_u-=mouse.moved.x*MOUSE_POINTS/(map_size*map_zoom); map_v-=mouse.moved.y*MOUSE_POINTS/(map_size*map_zoom); map_bound(); }
        return;
    }
    if inv_open && mouse.wheel!=0 inv_wheel(mouse.wheel>0);
    was:=inv_open; inv_control(page_key(.INVENTORY),escape,page_key(.USE),page_key(.FIRE),page_key(.AIM),x*k,y*k,action_down(.STEADY),action_down(.SPRINT)); if was!=inv_open ui_play(.MENU);
}
MOUSE_POINTS :: 400.0;                 // about the points of the screen in one unit of mouse.moved

// A short press can begin and end between two pictures
page_key :: (a:Action)->bool { return action_down(a) || action_pressed(a); }

// Runs for the newest tick
round_after :: (m:*Motion_Input) {
    chute:=net_round.active && net_id && net_round_players[net_id-1].chute!=0;
    if net_combat.life!=view_life || (chute && !view_chute) { m.yaw=net_player.yaw; m.pitch=net_player.pitch; view_before=net_player; }
    if view_chute && !chute m.pitch=net_player.pitch;
    view_life=net_combat.life; view_chute=chute;
}
view_life:u32=0xffffffff; view_chute:bool;
tick_after :: () { door_tick(); steps_tick(); hud_find_target(*net_player,*net_combat,vehicle_seated(net_id)); }

person_name :: (id:u32)->string { if id && id<=NET_SLOTS { name:=text_of(net_names[id-1]); if name.count return name; } return tprint("Player %",id); }

//
// The results stay until the next match
//

result_time: float;
results_shown :: ()->bool { return net_id && !net_watch && net_round.active && !net_round.training && net_round_players[net_id-1].place!=0; }
watch_allowed :: ()->bool { return net_round.active && !net_round.training && net_round.phase==ROUND_LIVE && net_id && net_combat.hp<=0 && net_round.remain>0; }
ordinal :: (n:int)->string { e:=n%10; if (n%100<11 || n%100>13) && e>=1 && e<=3 { ends:=string.["st","nd","rd"]; return tprint("%%",n,ends[e-1]); } return tprint("%th",n); }
CAUSE_NAMES :: string.["AR-15","Shotgun","AK-47",".44 Magnum","Hunting rifle","Bare hands","The gas","The bombs","The county itself","M1911A1","R380","M9","Makeshift bow","Wooden bow","Recurve bow","Combat knife","Machete","Frag grenade","Molotov","Gas grenade","A car"];
cause_name :: (cause:u32)->string { names:=CAUSE_NAMES; if cause>=1 && cause<=21 return names[cause-1]; return "The county itself"; }
cause_item :: (cause:u32)->u32 {
    if cause>=1 && cause<=5 return cast(u32)gun_items[cause-1]; if cause>=10 && cause<=17 return cast(u32)gun_items[cause-5];
    if cause>=CAUSE_FRAG && cause<=CAUSE_FUMES return cause-CAUSE_FRAG+16; return 0;
}
results_draw :: () {
    result_time+=delta; r:=*net_round_players[net_id-1]; won:=net_combat.hp>0; team:=net_round.size>1; if team && r.team_place==1 won=true;
    known:=!team || r.team_place!=0; place:=cast(int)r.place; if team && r.team_place && r.team_place!=0xffffffff place=cast(int)r.team_place;
    ui_space(1,0,0); box(0,0,screen.x,screen.y,.{0.02,0.04,0.05,0.6*clamp(result_time,0,1)}); ui_part(0.5,0.5); slide:=(1-clamp(result_time*2,0,1))*40;
    card(-380,-250+slide,760,470,0.94);
    word(ifx won then "LAST ONE IN RILL COUNTY" else (ifx known then "OUT" else "DOWN"),-344,-196+slide,40,ifx won then ROAD else CREAM);
    if known word(tprint(ifx team then "Your team came %" else "You came %",ordinal(place)),-344,-142+slide,26,FADED); else word("Your team plays on",-344,-142+slide,26,FADED);
    if !won || net_combat.hp<=0 {
        y:= -84+slide; box(-344,y-26,688,72,faint(CREAM,0.07));
        if r.killer && r.killer!=net_id { word(tprint("Taken out by %",person_name(r.killer)),-328,y-4,22,CREAM,0,500); word(tprint("% with % health left",cause_name(r.reason),hp_shown(clamp(r.killer_hp,0,100))),-328,y+26,17,FADED); }
        else { word("Taken out by",-328,y-4,17,FADED); word(cause_name(r.reason),-328,y+24,24,CREAM); }
        gun:=cause_item(r.reason); if gun item_icon(gun,300,y+10,66);
    }
    score:=cast(int)round_score(cast(int)r.place,net_round.size); rows:=string.["Place","Kills","Score"]; y:=16+slide;
    for rows {
        word(it,-344,y,22,FADED); if it_index==0 { word(ordinal(place),60,y,24,CREAM,1); word(tprint("%",score),344,y,24,CREAM,1); } else if it_index==1 { word(tprint("%",r.kills),60,y,24,CREAM,1); word(tprint("%",r.points),344,y,24,CREAM,1); } else word(tprint("%",score+cast(int)r.points),344,y,34,ROAD,1);
        box(-344,y+22,688,1,faint(CREAM,0.15)); y+=46;
    }
    if watch_allowed() && result_time>=1 { text:=tprint("% to watch the others",key_for("JUMP")); if told_panel.rest text=tprint("%. Only bots are left: % s",text,told_panel.rest); word(text,-344,186+slide,20,ROAD); } word(tprint("% for the next match",key_for("PANEL")),344,186+slide,17,FADED,1);
}

//
// Top left: who is left. Below it: who fell, and the team.
//

Feed_Row :: struct { feed:Round_Feed; time:float64; }
feed_rows: [12] Feed_Row; feed_seen: u32; feed_known: bool;
feed_tick :: () {
    n:=net_round.feed_count; if !feed_known || n<feed_seen { feed_seen=n; feed_known=true; for *r:feed_rows r.*=.{}; return; }
    while feed_seen<n { if n-feed_seen>12 { feed_seen=n-12; } for < i:1..11 feed_rows[i]=feed_rows[i-1]; feed_rows[0]=.{net_round.feed[feed_seen%16],time}; feed_seen+=1; }
}
FEED_LAST :: 5.0;
feed_draw :: (top:float) {
    ui_part(0,0); y:=top;
    for *e:feed_rows {
        if !e.feed.victim || it_index>=6 break; age:=cast(float)(time-e.time); if age>FEED_LAST+0.2 break;
        a:=clamp((FEED_LAST+0.2-age)*5,0,1)*(1-0.12*cast(float)it_index); x:float=40; mine:=e.feed.victim==net_id || e.feed.killer==net_id;
        killer:=""; if e.feed.killer killer=person_name(e.feed.killer); victim:=person_name(e.feed.victim); gun:=cause_item(e.feed.cause); cause:=cause_name(e.feed.cause);
        wide:=word_width(killer,18)+word_width(victim,18)+40+ifx gun then 48.0 else word_width(cause,15)+14; if e.feed.award&FEED_HEAD wide+=word_width("HEAD",13)+10;
        box(28,y-16,wide,32,faint(INK,0.7*a)); if mine box(28,y-16,3,32,faint(ROAD,a));
        if killer.count { word(killer,x,y,18,faint(ifx e.feed.killer==net_id then ROAD else CREAM,a)); x+=word_width(killer,18)+8; }
        if gun { box(x-3,y-14,38,28,faint(PLATE,0.8*a)); item_icon(gun,x+16,y,34,a); x+=42; } else { word(cause,x,y,15,faint(CREAM,0.75*a)); x+=word_width(cause,15)+10; }
        if e.feed.award&FEED_HEAD { word("HEAD",x,y,13,.{1,0.55,0.42,a}); x+=word_width("HEAD",13)+10; }
        word(victim,x,y,18,faint(ifx e.feed.victim==net_id then ROAD else CREAM,a)); y+=36;
        if e.feed.killer && e.feed.assist { word(tprint("with %, % in a hundred",person_name(e.feed.assist),e.feed.share/100),44,y-6,14,faint(FADED,a)); y+=18; }
    }
}
counter_draw :: (r:*Round_Player) {
    ui_part(0,0); n:=cast(int)net_round.remain; live:=r.phase==ROUND_LIVE && !net_round.training; what:="LEFT"; if net_round.training what=ifx n==1 then "PLAYER" else "PLAYERS";
    card(28,28,ifx live then 330.0 else 190.0,62,0.72); word(tprint("%",n),44,60,40); word(what,52+word_width(tprint("%",n),40),66,18,FADED);
    if live {
        if net_round.size==1 { word(tprint("%",r.kills),222,52,24,CREAM,1); word("KILLS",230,53,14,FADED); } else { word(tprint("%",net_round.teams),222,52,24,CREAM,1); word("TEAMS",230,53,14,FADED); }
        word(tprint("%",round_score(n,net_round.size)+r.points),222,76,18,ROAD,1); word(tprint("SCORE  +% A KILL",round_price(n,net_round.size)),230,77,12,FADED);
    } else if net_round.training { word(tprint("%",r.kills),28+150,60,24,CREAM,1); word("K",28+156,62,14,FADED); }
}
team_draw :: (r:*Round_Player) {
    ui_part(0,0.5); y:float= -80;
    for i:0..NET_SLOTS-1 {
        q:=*net_round_players[i]; id:=cast(u32)i+1; if q.team!=r.team || !q.phase continue;
        f:*Fighter; if id==net_id f=*net_combat; for j:0..net_remote_count-1 if net_remote_ids[j]==id f=*net_remote_combat[j]; if !f continue;
        a:=ifx f.hp>0 then 1.0 else 0.45; color:=hex_color(team_color(q.color)); box(28,y-16,250,32,faint(INK,0.6*a)); box(28,y-16,4,32,faint(color,a));
        word(person_name(id),42,y-3,17,faint(CREAM,a),0,150); word(tprint("%",q.kills),268,y-2,17,faint(FADED,a),1); part:=clamp(f.hp/100,0,1); box(42,y+10,200,3,faint(CREAM,0.15)); box(42,y+10,200*part,3,ifx part<0.35 then RED else GREEN); y+=36;
    }
}

//
// Top right: the way one looks, the square of the map, and the gas
//

corner_draw :: (r:*Round_Player,g:*Round_Zone) {
    ui_part(1,0); names:=string.["N","NNE","NE","ENE","E","ESE","SE","SSE","S","SSW","SW","WSW","W","WNW","NW","NNW"];
    facing:= -camera.yaw; i:=(cast(int)floor(facing*8/3.141593+0.5)%16+16)%16; card(-218,28,190,46,0.72); word(names[i],-130,52,28,CREAM,1);
    p:=*view_self; u,v:=map_place(p.x,p.z); col:=cast(int)floor(u*8); row:=cast(int)floor(v*8); letters:=string.["A","B","C","D","E","F","G","H"]; if col>=0 && col<8 && row>=0 && row<8 word(tprint("%%",letters[col],row+1),-44,52,28,FADED,1);
    if r.phase!=ROUND_LIVE || net_round.training return;
    line:="GAS MOVES IN"; if !g.wave line="SAFE ZONE SHOWN IN"; clock:="";
    if g.waiting { left:=hud_up(cast(float)g.left); if left%60<10 clock=tprint("%:0%",left/60,left%60); else clock=tprint("%:%",left/60,left%60); } else line=ifx g.r==0 then "NO SAFE PLACE LEFT" else "THE GAS IS MOVING";
    w:=word_width(line,18)+32+ifx clock.count then word_width(clock,24)+14 else 0.0; card(-28-w,82,w,42,0.72); word(line,-12-w,104,18,ifx g.waiting then FADED else ROAD); if clock.count word(clock,-44,104,24,CREAM,1);
    out:=round_exposed(g,p.x,p.z); safe:=g.known && !out && g.tr>0 && (p.x-g.tx)*(p.x-g.tx)+(p.z-g.tz)*(p.z-g.tz)>g.tr*g.tr;
    if !out && !safe return;
    dx:=cast(float)(g.tx-p.x); dz:=cast(float)(g.tz-p.z); far:=max(0,sqrt(dx*dx+dz*dz)-cast(float)g.tr); text:=tprint("% m to the next zone",cast(int)far); if out text="YOU ARE IN THE GAS"; w=word_width(text,19)+74;
    box(-28-w,132,w,42,faint(ifx out then RED else INK,0.78)); word(text,-44,154,19,CREAM,1); if g.r>0 || g.tr>0 { way:=atan2(dx,-dz)+camera.yaw; x:= -w+2; for j:0..9 { d:=cast(float)(j-5)*2; spot(x+sin(way)*d,154-cos(way)*d,2.4+0.55*cast(float)(9-j),CREAM); } }
}
notice_draw :: (r:*Round_Player,g:*Round_Zone) {
    s:=net_round.seconds; text:="";
    if r.phase==ROUND_FORT { if net_round.countdown>0 text=tprint("The match starts in %",net_round.countdown); else if !told_panel.by_hand text="Waiting for more people"; else if told_panel.going text="Waiting for the others to come in"; else text=ifx panel_mine() then tprint("% opens the match, where you can start it",key_for("PANEL")) else "Waiting for an admin to start the match"; }
    else if (s>=120 && s<126 && !net_round.filled) || (net_round.filled && s>=2 && s<8) text="The safe zone is on the map";
    else if g.wave>0 && g.waiting && g.left<=5 text="The gas is about to move";
    else if g.wave>0 && g.waiting && g.left<=180 && g.left>175 text="Three minutes until the gas moves";
    if !text.count || inv_open || panel_open || net_watch return; ui_part(0.5,0); w:=word_width(text,24)+52; card(-w*0.5,90,w,48,0.8); word(text,0,115,24,CREAM,0.5);
}

//
// The printed map, with the zones on it
//

map_ring :: (x:float64,z:float64,r:float64,size:float,color:Vector4) {
    u,v:=map_place(cast(float)x,cast(float)z); cx:=map_left+(u-map_u)*map_zoom*map_size; cy:=map_top+(v-map_v)*map_zoom*map_size; radius:=cast(float)r/8192*map_zoom*map_size;
    n:=clamp(cast(int)(radius*6.283185/size),12,1400);
    for i:0..n-1 { a:=6.283185*cast(float)i/cast(float)n; px:=cx+radius*sin(a); py:=cy-radius*cos(a); if px>map_left && py>map_top && px<map_left+map_size && py<map_top+map_size spot(px,py,size,color); }
}
map_draw :: () {
    ui_space(1,0,0); box(0,0,screen.x,screen.y,.{0.02,0.05,0.06,0.5}); map_size=min(screen.x,screen.y)*0.93; map_left=(screen.x-map_size)*0.5; map_top=(screen.y-map_size)*0.5; map_bound();
    k:=max(1,screen.y/1080); box(map_left-4*k,map_top-4*k,map_size+8*k,map_size+8*k,INK); part:=1/map_zoom;
    draw_picture(map_picture,map_left,map_top,map_size,map_size,.{1,1,1,1},.{map_u,map_v},.{map_u+part,map_v+part});
    g:Round_Zone; if net_round.active && !net_round.training && net_round_players[net_id-1].phase>=ROUND_LIVE g=round_public_zone();
    if g.known {
        // The gas, in strips outside its circle
        if g.r>0 {
            u,v:=map_place(cast(float)g.x,cast(float)g.z); cx:=map_left+(u-map_u)*map_zoom*map_size; cy:=map_top+(v-map_v)*map_zoom*map_size; radius:=cast(float)g.r/8192*map_zoom*map_size; gas:=Vector4.{0.55,0.55,0.05,0.34}; row:=3*k; y:=map_top; end:=map_left+map_size;
            while y<map_top+map_size { h:=min(row,map_top+map_size-y); d:=abs(y+h*0.5-cy); half:float; if d<radius half=sqrt(radius*radius-d*d); a:=clamp(cx-half,map_left,end); b:=clamp(cx+half,map_left,end); if half<=0 { a=end; b=end; } box(map_left,y,a-map_left,h,gas); box(b,y,end-b,h,gas); y+=h; }
            map_ring(g.x,g.z,g.r,3*k,RED);
        }
        if g.tr>0 map_ring(g.tx,g.tz,g.tr,3*k,.{0.05,0.28,0.55,1});
    }
    if net_round.active && net_round.supply_tick { u,v:=map_place(net_round.supply_x,net_round.supply_z); x:=(u-map_u)*map_zoom; y:=(v-map_v)*map_zoom; if x>0 && y>0 && x<1 && y<1 item_icon(SUPPLY_ITEM,map_left+x*map_size,map_top+y*map_size,40*k); }
    if net_round.active && net_round.size>1 for i:0..net_remote_count-1 { id:=net_remote_ids[i]; if net_round_players[id-1].team==net_round_players[net_id-1].team && net_remote_combat[i].hp>0 map_mark(*net_remotes[i],hex_color(team_color(net_round_players[id-1].color)),k); }
    map_mark(*view_self,RED,k); word("Wheel: closer   Drag: move",map_left+map_size-12*k,map_top+map_size+14*k,14*k,FADED,1);
}
map_mark :: (p:*Walker,color:Vector4,k:float) {
    u,v:=map_place(p.x,p.z); x:=(u-map_u)*map_zoom; y:=(v-map_v)*map_zoom; if map_zoom>1 && (x<0 || y<0 || x>1 || y>1) return;
    px:=map_left+clamp(x,0.01,0.99)*map_size; py:=map_top+clamp(y,0.01,0.99)*map_size; spot(px,py,15*k,INK); spot(px,py,11*k,CREAM); spot(px,py,8*k,color);
    for i:3..8 { d:=cast(float)i*3*k; s:=(9-cast(float)i)*1.7*k; spot(px-sin(p.yaw)*d,py-cos(p.yaw)*d,s+2*k,INK); } for i:3..8 { d:=cast(float)i*3*k; spot(px-sin(p.yaw)*d,py-cos(p.yaw)*d,(9-cast(float)i)*1.7*k,color); }
}

//
// The wheel: a held key opens it, the mouse picks and letting go plays
//

wheel_held: bool; wheel_x,wheel_y: float; wheel_ids: [12] u32; wheel_count,wheel_choice: int; wheel_refused: float64;
wheel_show :: ()->bool {
    p:=*net_player; f:=*net_combat; car,seat:=vehicle_ride(net_id);
    if f.hp<=0 || p.prone || f.throw_tick || f.reload_ticks || p.stance_timer>0 || p.roll!=0 || (seat && car.kind!=CAR_ATV) return false;
    wheel_count=0; for id:1..EMOTES if wheel_count<12 && emote_rows[id].name.count && emote_available(p,id,net_id) { wheel_ids[wheel_count]=cast(u32)id; wheel_count+=1; }
    if !wheel_count return false; wheel_x=0; wheel_y=0; wheel_choice=0; wheel_open=true; ui_play(.EMOTE); return true;
}
// True keeps the view still
wheel_input :: (x:float,y:float)->bool {
    held:=action_down(.EMOTE) && !pages_open() && !net_watch; struck:=held && !wheel_held; wheel_held=held;
    if struck && !wheel_open && !wheel_show() wheel_refused=time+1.2; if !wheel_open return false;
    wheel_x+=x; wheel_y+=y; n:=sqrt(wheel_x*wheel_x+wheel_y*wheel_y); if n>110 { wheel_x*=110/n; wheel_y*=110/n; }
    last:=wheel_choice; wheel_choice=0;
    if n>22 { best:float= -1000000; for i:0..wheel_count-1 { a:=6.283185*cast(float)i/cast(float)wheel_count; d:=wheel_x*sin(a)-wheel_y*cos(a); if d>best { best=d; wheel_choice=i+1; } } } if wheel_choice && wheel_choice!=last ui_play(.TAB);
    if net_combat.hp<=0 || action_down(.FIRE) || action_down(.AIM) { wheel_open=false; return false; }
    if held return true;
    id:u32; if wheel_choice id=wheel_ids[wheel_choice-1]; wheel_open=false; ui_play(ifx id then .SELECT else .CLOSE); if item_free() net_item=.{0,0,0,id,0,EMOTE_OP}; return true;
}
wheel_draw :: () {
    if time<wheel_refused hud_banner("Not in this position",-180,20); if !wheel_open return; ui_part(0.5,0.5);
    for i:0..wheel_count-1 { a:=6.283185*cast(float)i/cast(float)wheel_count; x:=170*sin(a); y:= -130*cos(a); on:=wheel_choice==i+1; box(x-70,y-24,140,48,faint(INK,ifx on then 0.95 else 0.7)); if on frame_box(x-70,y-24,140,48,2,ROAD); word(emote_rows[wheel_ids[i]].name,x,y,20,ifx on then ROAD else CREAM,0.5); }
    spot(wheel_x,wheel_y,8,CREAM);
}

gas_tint: float;
pages_draw :: () {
    g:=round_public_zone(); choking:=net_round.active && !net_round.training && net_id && net_round_players[net_id-1].phase==ROUND_LIVE && !round_flying(net_id) && round_exposed(*g,camera.position.x,camera.position.z);
    gas_tint+=((ifx choking then 1.0 else 0.0)-gas_tint)*min(1,delta*1.5); if gas_tint>0.01 { ui_space(1,0,0); box(0,0,screen.x,screen.y,.{0.60,0.60,0.22,0.24*gas_tint}); }
    if !net_id { watch_draw(); panel_draw(); return; }
    defer panel_draw();
    r:=*net_round_players[net_id-1]; feed_tick();
    if !results_shown() result_time=0;
    if !watch_flying() hud_draw(); if hud_hidden && !inv_open && !map_open && !results_shown() return;
    if results_shown() { results_draw(); return; }
    if map_open map_draw();
    if net_round.active {
        g:Round_Zone; if r.phase>=ROUND_LIVE g=round_public_zone();
        if !map_open && !inv_open { counter_draw(r); feed_draw(122); if net_round.size>1 team_draw(r); }
        if !map_open { corner_draw(r,*g); notice_draw(r,*g); }
    }
    watch_draw();
    inv_draw(); wheel_draw();
}
