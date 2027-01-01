//
// What one hears: shots, steps, cars, fires and the county itself. Also turns what the server tells into effects.
//

Sound_Kind :: struct { first:s32; takes:s32; }      // takes of one thing lie in sound_list
sound_list: [256] s32; sound_list_count: int;
sound_bank :: (name:string,takes:int=0)->Sound_Kind {
    k:Sound_Kind; k.first=cast(s32)sound_list_count;
    if !takes { s:=find_sound(name); if s>=0 { sound_list[sound_list_count]=s; sound_list_count+=1; k.takes=1; } return k; }
    for 1..takes { s:=find_sound(tprint("%_%",name,it)); if s>=0 && sound_list_count<256 { sound_list[sound_list_count]=s; sound_list_count+=1; k.takes+=1; } }
    return k;
}
sound_take :: (k:Sound_Kind)->s32 { if !k.takes return -1; return sound_list[k.first+cast(int)fx_roll(0,cast(float)k.takes-0.001)]; }

// In the air of the county, loud enough to matter
play_at :: (k:Sound_Kind,at:Vector3,reach:float,volume:float=1,pitch:float=1) {
    s:=sound_take(k); if s<0 || length(at-camera.position)>reach return; start_sound_at(s,at,reach,volume,pitch*fx_roll(0.96,1.04),false);
}
// At one's own ears
play_here :: (k:Sound_Kind,volume:float=1,pitch:float=1) { s:=sound_take(k); if s>=0 start_sound(s,volume,pitch*fx_roll(0.98,1.02),false); }
sound_near :: (name:string,at:Vector3,reach:float,volume:float,pitch:float) { s:=find_sound(name); if s>=0 start_sound_at(s,at,reach,volume,pitch,false); }

// Later, because sound takes its time, or hands do
Later :: struct { k:Sound_Kind; at:Vector3; when,reach,volume,pitch:float; here:bool; }
laters: [64] Later; later_count: int;
play_later :: (k:Sound_Kind,at:Vector3,wait:float,reach:float,volume:float,pitch:float=1,here:=false) { if later_count<64 { laters[later_count]=.{k,at,time+wait,reach,volume,pitch,here}; later_count+=1; } }
later_step :: () { i:=0; while i<later_count { l:=laters[i]; if time<l.when { i+=1; continue; } later_count-=1; laters[i]=laters[later_count]; if l.here play_here(l.k,l.volume,l.pitch); else play_at(l.k,l.at,l.reach,l.volume,l.pitch); } }

shot_fire,shot_far,shot_load: [14] Sound_Kind;
snd_step: [5] Sound_Kind;              // road, dirt, wood, metal, water
snd_impact: [5] Sound_Kind;            // stone, dirt, wood, metal, glass
snd_blast,snd_blast_far,snd_bolt,snd_pump,snd_shell,snd_dry,snd_pin,snd_bounce,snd_bottle,snd_by,snd_crash,snd_crate,snd_pick,snd_zip,snd_punch,snd_slash,snd_arrow,snd_draw,snd_loose: Sound_Kind;
snd_flesh,snd_helmet,snd_vest,snd_hurt,snd_death,snd_land,snd_cough,snd_cloth,snd_bandage,snd_medkit,snd_chute,snd_open,snd_close,snd_fence,snd_glass,snd_wood,snd_metal,snd_car_door,snd_starter: Sound_Kind;
snd_warning,snd_start,snd_win,snd_lose,snd_birds,snd_bomb: Sound_Kind;
sounds_open :: () {
    guns:=string.["","rifle","shotgun","heavy","magnum","hunting","pistol_a","pistol_b","pistol_c","bow_makeshift","bow_wood","bow_recurve","knife","machete"];
    for g:1..13 { shot_fire[g]=sound_bank(tprint("%_fire",guns[g]),3); shot_far[g]=sound_bank(tprint("%_far",guns[g])); shot_load[g]=sound_bank(tprint("%_reload",guns[g])); }
    steps:=string.["road","dirt","wood","metal","water"]; for steps snd_step[it_index]=sound_bank(tprint("step_%",it),4);
    hits:=string.["stone","dirt","wood","metal","glass"]; for hits snd_impact[it_index]=sound_bank(tprint("impact_%",it),ifx it_index==4 then 2 else 3);
    snd_blast=sound_bank("explosion",3); snd_blast_far=sound_bank("explosion_far"); snd_bolt=sound_bank("bolt"); snd_pump=sound_bank("pump"); snd_shell=sound_bank("shell_in"); snd_dry=sound_bank("dry_fire"); snd_pin=sound_bank("pin"); snd_bounce=sound_bank("frag_bounce"); snd_bottle=sound_bank("molotov_break");
    snd_by=sound_bank("bullet_by",4); snd_crash=sound_bank("crash",3); snd_crate=sound_bank("crate_open"); snd_pick=sound_bank("pickup",3); snd_zip=sound_bank("zip"); snd_punch=sound_bank("punch",3); snd_slash=sound_bank("slash",2); snd_arrow=sound_bank("arrow_hit"); snd_draw=sound_bank("bow_draw"); snd_loose=sound_bank("bow_loose");
    snd_flesh=sound_bank("hit_flesh",3); snd_helmet=sound_bank("hit_helmet"); snd_vest=sound_bank("hit_vest",2); snd_hurt=sound_bank("hurt",4); snd_death=sound_bank("death",2); snd_land=sound_bank("land",2); snd_cough=sound_bank("cough",2); snd_cloth=sound_bank("cloth",3); snd_bandage=sound_bank("bandage"); snd_medkit=sound_bank("medkit");
    snd_chute=sound_bank("chute_open"); snd_open=sound_bank("door_open"); snd_close=sound_bank("door_close"); snd_fence=sound_bank("fence_rattle"); snd_glass=sound_bank("glass_break",3); snd_wood=sound_bank("wood_break",2); snd_metal=sound_bank("metal_hit"); snd_car_door=sound_bank("car_door"); snd_starter=sound_bank("starter");
    snd_warning=sound_bank("gas_warning"); snd_start=sound_bank("round_start"); snd_win=sound_bank("round_win"); snd_lose=sound_bank("round_lose"); snd_birds=sound_bank("birds",4); snd_bomb=sound_bank("bomb_fall");
    loops_open();
}

//
// Loops that follow something. Whoever wants one asks again in every picture, and what nobody asked for fades away.
//

Loop :: struct { key:u32; id:int; volume,pitch:float; asked,here:bool; }
loops: [40] Loop;
loop_idle,loop_mid,loop_high,loop_atv_idle,loop_atv_high,loop_skid,loop_siren,loop_horn,loop_fire,loop_gas,loop_smoke,loop_plane,loop_chute,loop_wind,loop_forest,loop_crickets,loop_water,loop_breath,loop_theme: s32;
loops_open :: () {
    loop_idle=find_sound("engine_idle_loop"); loop_mid=find_sound("engine_mid_loop"); loop_high=find_sound("engine_high_loop"); loop_atv_idle=find_sound("atv_idle_loop"); loop_atv_high=find_sound("atv_high_loop");
    loop_skid=find_sound("skid_loop"); loop_siren=find_sound("siren_loop"); loop_horn=find_sound("horn"); loop_fire=find_sound("fire_loop"); loop_gas=find_sound("gas_loop"); loop_smoke=find_sound("smoke_loop"); loop_plane=find_sound("plane_loop"); loop_chute=find_sound("chute_wind_loop");
    loop_wind=find_sound("wind_loop"); loop_forest=find_sound("forest_loop"); loop_crickets=find_sound("crickets_loop"); loop_water=find_sound("water_loop"); loop_breath=find_sound("breath_loop"); loop_theme=find_sound("theme");
}
loop_ask :: (key:u32,sound:s32,at:Vector3,reach:float,volume:float,pitch:float=1,here:=false) {
    if sound<0 || (volume<0.01) return; if !here && length(at-camera.position)>reach return; empty:*Loop;
    for *l:loops { if l.id && l.key==key { l.asked=true; l.volume+=(volume-l.volume)*min(1,delta*8); l.pitch=pitch; if !change_sound(l.id,l.volume,pitch) { l.id=0; return; } if !l.here move_sound(l.id,at); return; } if !l.id empty=l; }
    if !empty return; id:=ifx here then start_sound(sound,0.01,pitch,true) else start_sound_at(sound,at,reach,0.01,pitch,true); if id empty.*=.{key,id,0.01,pitch,true,here};
}
loops_step :: () { for *l:loops if l.id { if !l.asked { stop_sound(l.id,0.25); l.*=.{}; } l.asked=false; } }

surface_bank :: (surface:int)->int { rows:=u8.[0,0,1,1,2,3,3,3,3,3,4,4,2]; return cast(int)rows[clamp(surface,0,12)]; }
step_sound :: (cue:int,surface:int,low:bool,shoe:int,at:Vector3,own:bool) {
    shoes:=float.[1,0.72,0.5,0.45]; volume:float=ifx cue==STEP_RUN then 0.55 else 0.34; if low volume*=0.45; volume*=shoes[clamp(shoe,0,3)];
    k:=snd_step[surface_bank(surface)]; if cue==STEP_LAND { if own play_here(snd_land,0.5); else play_at(snd_land,at,35,0.7); }
    if own play_here(k,volume*0.55); else play_at(k,at,40,volume);
}

//
// What changed about somebody since the last picture
//

Heard :: struct { life,shots,stage,heal,throw_kind,seat:u32; reload,throw_tick,punch,chute,cough:float; alive,known:bool; seen:float; }
heard_people: [NET_SLOTS+1] Heard;
person_heard :: (id:u32,a:*Act,p:*Walker,own:bool) {
    h:=*heard_people[id]; at:=Vector3.{p.x,p.ground+p.y+1.4-0.5*p.crouch-p.flat,p.z}; fresh:=!h.known || h.life!=a.life || time-h.seen>0.6;
    if !fresh {
        if a.alive && a.shots!=h.shots && a.gun && !a.throwing {
            way:=Vector3.{-sin(p.yaw)*cos(p.pitch),sin(p.pitch),-cos(p.yaw)*cos(p.pitch)}; muzzle:=to3(body_hands[id]); if length(muzzle-at)>3 muzzle=at+way*0.5; fx_shot(id,a.gun,muzzle,way,own);
            gun:=cast(int)a.gun; d:=length(at-camera.position); bow:=gun_bow(a.gun);
            if own play_here(shot_fire[gun],ifx bow then 0.45 else 0.62); else if bow play_at(shot_fire[gun],at,45,0.6); else { if d<220 play_at(shot_fire[gun],at,240,1); if d>70 play_later(shot_far[gun],at,d/343,720,clamp((d-70)/80,0.2,0.8)); }
            if a.gun==GUN_HUNT play_later(snd_bolt,at,0.5,25,ifx own then 0.4 else 0.5,1,own); if a.gun==GUN_SG play_later(snd_pump,at,0.28,25,ifx own then 0.4 else 0.5,1,own);
        }
        if a.reloading && a.gun && (h.reload<=0 || a.reload+2<h.reload || h.stage!=a.stage) {
            if a.gun==GUN_SG { if a.stage==RELOAD_CLOSE hand_sound(snd_pump,at,own,0.4); else hand_sound(snd_shell,at,own,0.45); } else if h.reload<=0 hand_sound(shot_load[a.gun],at,own,0.5);
        }
        if a.throwing && h.throw_tick<=0 hand_sound(snd_pin,at,own,0.5);
        if a.heal && !h.heal hand_sound(ifx a.heal==2 then snd_medkit else snd_bandage,at,own,0.5);
        if a.punch>0 && h.punch<=0 { if gun_blade(a.gun) hand_sound(shot_fire[a.gun],at,own,0.5); else hand_sound(snd_cloth,at,own,0.4); }
        if a.seat!=h.seat play_at(snd_car_door,at,45,0.7);
        if a.chute>0 && h.chute<=0 { if own play_here(snd_chute,0.6); else play_at(snd_chute,at,60,0.8); }
        if a.cough_left>0 && h.cough<=0 hand_sound(snd_cough,at,own,0.6);
        if !a.alive && h.alive { play_at(snd_death,at,45,0.8); fx_flesh(at); }
    }
    h.*=.{a.life,a.shots,a.stage,a.heal,a.throw_kind,a.seat,ifx a.reloading then max(a.reload,0.01) else 0.0,ifx a.throwing then max(a.throw_tick,0.01) else 0.0,a.punch,a.chute,a.cough_left,a.alive,true,time};
    if a.chute>0 && !a.land && a.alive loop_ask(70000+id,loop_chute,at,ifx own then 1000.0 else 40.0,ifx own then 0.30 else 0.25,1,own);
}
hand_sound :: (k:Sound_Kind,at:Vector3,own:bool,volume:float) { if own play_here(k,volume); else play_at(k,at,22,volume); }

//
// What the server tells, in its order and when the picture has come to it
//

told_sounds,told_direct,told_blasts,told_loot,told_breaks: u32; told_known: bool; told_phase: u32; told_waiting: bool; told_placed: bool;
by_rows: [128] u32;
door_heard: [NET_DOORS] u32;
hit_mark :: (cue:int) { if time>=hit_until hit_until=time+0.15; hit_head=cue==3 || cue==4 || cue==6; }
events_forget :: () {
    told_sounds=net_sound_count; told_direct=net_sound_count; told_blasts=net_explosion_count; told_loot=net_loot_count; told_breaks=net_break_count; told_known=true;
    for *h:heard_people h.*=.{}; for *d:door_heard d.*=0; for i:0..net_door_count-1 door_heard[i]=net_doors[i].serial; effects_forget(); later_count=0;
}
events_step :: () {
    if !told_known || told_sounds>net_sound_count || told_blasts>net_explosion_count || told_breaks>net_break_count || told_loot>net_loot_count { events_forget(); return; }
    if net_sound_count-told_direct>NET_SOUNDS told_direct=net_sound_count-NET_SOUNDS; if net_sound_count-told_sounds>NET_SOUNDS told_sounds=net_sound_count-NET_SOUNDS;
    while told_direct<net_sound_count { // what one did oneself does not wait
        e:=*net_sounds[told_direct%NET_SOUNDS]; told_direct+=1; if e.owner!=net_id continue;
        if e.kind==SOUND_HIT { hit_mark(e.tag); cue:=snd_flesh; if e.tag==2 || e.tag==5 cue=snd_vest; else if e.tag==4 || e.tag==6 cue=snd_helmet; play_here(cue,ifx e.tag==3 then 0.6 else 0.45,ifx e.tag==3 then 0.85 else 1.15); }
        if e.kind==SOUND_CONTACT && (e.flags&1) hit_mark(ifx e.flags&8 then 3 else 1);
    }
    while told_sounds<net_sound_count {
        e:=*net_sounds[told_sounds%NET_SOUNDS]; if view_count && view_past<cast(float64)e.tick break; told_sounds+=1; if view_count && view_past-cast(float64)e.tick>24 continue;
        at:=Vector3.{e.x,e.y,e.z}; up:=Vector3.{cast(float)e.normal[0]/127,cast(float)e.normal[1]/127,cast(float)e.normal[2]/127}; flat:=length(up)<0.5; if !flat up=normalize(up);
        if e.kind=={
            case SOUND_STEP; if e.owner!=net_id step_sound(cast(int)(e.flags&3)+1,e.tag,(e.flags&4)!=0,cast(int)(e.flags>>3)&3,at,false);
            case SOUND_IMPACT;
                bank:=surface_bank(e.tag); banks:=snd_impact[ifx e.flags&1 then 3 else ifx bank==4 then 1 else bank];
                if (e.flags&8) && !(e.flags&1) play_at(snd_arrow,at,40,0.8); else if length(at-camera.position)<45 play_at(banks,at,45,ifx e.flags&2 then 0.3 else 0.6); if !flat fx_impact(ifx e.flags&1 then 5 else cast(int)e.tag,e.flags,at,up,e.key);
            case SOUND_HIT;
                flesh:=e.tag==1 || e.tag==3; if flesh fx_flesh(at);
                if e.victim==net_id { if flesh { play_here(snd_flesh,0.6); play_here(snd_hurt,0.45); } else play_here(ifx e.tag==2 || e.tag==5 then snd_vest else snd_helmet,0.6,0.85); } else if e.owner!=net_id play_at(snd_flesh,at,40,0.7);
            case SOUND_CRASH; if e.tag==4 play_at(snd_flesh,at,60,1,0.7); else { k:=snd_crash; k.first+=cast(s32)e.tag-1; k.takes=1; play_at(k,at,110,0.9); }
            case SOUND_CONTACT; play_at(ifx e.flags&2 then snd_slash else snd_punch,at,40,0.8); if e.flags&1 { if e.victim==net_id play_here(snd_hurt,0.45); if e.flags&2 fx_flesh(at); } else if !flat fx_impact(ifx e.tag==13 then 5 else cast(int)e.tag,16,at,up,0);
            case SOUND_MEDICAL; if e.owner!=net_id play_at(snd_cloth,at,30,0.6);
        }
    }
    if net_explosion_count-told_blasts>64 told_blasts=net_explosion_count-64;
    while told_blasts<net_explosion_count {
        b:=net_explosions[told_blasts%64]; if view_count && view_past<cast(float64)b.tick break; told_blasts+=1; if view_count && view_past-cast(float64)b.tick>90 continue;
        at:=Vector3.{b.x,b.y,b.z}; d:=length(at-camera.position); fx_blast(at,b.kind==2,false); if d<300 play_later(snd_blast,at,d/343,360,1); if d>150 play_later(snd_blast_far,at,d/343,2000,0.9);
        if b.kind==2 { nearest:*Vehicle_Frame; for i:0..view_car_count-1 { c:=*view_cars[i]; if length(Vector3.{c.x,c.y,c.z}-at)<4 nearest=c; } if nearest fx_pieces(nearest.kind,.[b.x,b.y,b.z]); }
    }
    while told_breaks<net_break_count {
        b:=*net_break_events[told_breaks]; told_breaks+=1; at:=Vector3.{b.x,b.y,b.z}; pane:=b.key>=PLACES; cover:u32; if !pane cover=cast(u32)cover_table.kind[b.key];
        mid:=at; if !pane { p:=*places[b.key]; mid=.{p.x,p.y+0.7,p.z}; }
        fx_broken(mid,cover,pane); if pane play_at(snd_glass,at,60,0.8); else if cover==5 play_at(snd_fence,mid,60,0.8); else if cover==6 || cover==1 play_at(snd_metal,mid,70,0.8); else play_at(snd_wood,mid,70,0.8);
        for *m:fx_marks if m.key && m.key==b.key+1 m.born=0;
    }
    if net_loot_count-told_loot>32 told_loot=net_loot_count-32;
    while told_loot<net_loot_count { e:=*net_loot_events[told_loot%32]; told_loot+=1; at:=Vector3.{e.x,e.y,e.z}; if e.kind==3 play_at(snd_bounce,at,45,0.7); else if e.owner==net_id play_here(ifx e.kind==2 then snd_pick else snd_zip,0.4); else play_at(snd_cloth,at,12,0.4); }
    for i:0..net_door_count-1 { d:=*net_doors[i]; if d.serial==door_heard[i] continue; old:=door_heard[i]; door_heard[i]=d.serial; if d.serial+40<net_door_serial && !old continue; panel:=solid_panel_lookup[d.key]; if panel { p:=*solid_panels[panel-1]; play_at(ifx d.open then snd_open else snd_close,.{p.base[0],p.base[1]+1,p.base[2]},35,0.7); } }
    // A bullet that passes one's head
    for *r:net_rounds { if r.arrow || by_rows[it_index]==r.tick || !r.weapon continue; age:=round_age(r,0); if age<1 continue; p,_v:=round_at_age(r,age); q,_w:=round_at_age(r,max(age-2,0)); d:=camera.position-to3(q); way:=to3(p)-to3(q); t:=clamp(dot(d,way)/max(dot(way,way),0.001),0,1); if length(d-way*t)<4 && length(camera.position-Vector3.{r.x,r.y,r.z})>12 { by_rows[it_index]=r.tick; play_at(snd_by,to3(q)+way*t,20,0.8); } }
}

molotovs: [64] u32;
things_heard :: () {
    _a,b,_f:=view_pair();
    if b for i:0..cast(int)b.frag_count-1 { g:=*b.frags[i]; if !g.phase continue; at:=Vector3.{g.x,g.y,g.z}; key:=80000+g.serial%5000; if g.kind==1 && molotovs[g.serial%64]!=g.serial { molotovs[g.serial%64]=g.serial; if g.age<60 play_at(snd_bottle,at,80,0.9); } loop_ask(key,ifx g.kind==1 then loop_fire else ifx g.kind==2 then loop_gas else loop_smoke,at,60,0.7*clamp((cast(float)THROW_LIFE[g.kind]-cast(float)g.age)/120,0,1)); }
    for i:0..view_car_count-1 {
        c:=*view_cars[i]; at:=Vector3.{c.x,c.y+0.6,c.z}; if length(at-camera.position)>230 continue; key:=10000+cast(u32)c.id*8;
        if c.damage>=100000 { if c.wreck_ticks<6*60 loop_ask(key+6,loop_fire,at,60,0.8); continue; }
        if c.damage>=80000 loop_ask(key+6,loop_fire,at,45,0.6);
        if c.occupants[0] && !c.engine_off && c.tank>0 && !c.starter && !c.hotwire {
            high:=clamp((c.rpm-900)/5200,0,1); power:=0.55+0.45*clamp(walk_abs(c.throttle),0,1); pitch:=0.75+0.75*high;
            if c.kind==CAR_ATV { loop_ask(key,loop_atv_idle,at,130,0.5*(1-high)*power,pitch); loop_ask(key+1,loop_atv_high,at,170,0.7*min(1,high*1.5)*power,0.7+0.6*high); }
            else { loop_ask(key,loop_idle,at,110,0.55*clamp(1-high*3,0,1),0.9+high); loop_ask(key+1,loop_mid,at,150,0.6*clamp(1-abs(high-0.4)*2.4,0,1)*power,0.7+0.8*high); loop_ask(key+2,loop_high,at,200,0.7*clamp(high*1.8-0.7,0,1)*power,0.55+0.6*high); }
        }
        if c.skid loop_ask(key+3,loop_skid,at,90,0.5); if c.siren loop_ask(key+4,loop_siren,at,230,0.6); if c.horn loop_ask(key+5,loop_horn,at,150,0.7); if c.starter && c.starter%90==1 && !starter_heard[c.id] { starter_heard[c.id]=true; play_at(snd_starter,at,50,0.7); } else if !c.starter starter_heard[c.id]=false;
    }
    age:=supply_age(); if age>=0 {
        flying,height,along:=supply_plane(age); if flying loop_ask(90001,loop_plane,.{net_round.supply_x,net_round.supply_y+height,net_round.supply_z+along},1100,1);
        drop:=age>=cast(float64)(supply_impact(0)-240) && age<SUPPLY_OVER; if drop && !bombs_heard play_at(snd_bomb,.{net_round.supply_x,net_round.supply_y+40,net_round.supply_z},500,0.9); bombs_heard=drop;
    }
}
starter_heard: [VEHICLES] bool; bombs_heard: bool;
own_steps: Step_State; dry_held: bool; crate_busy: bool;
// Once for each tick of one's own, after it was predicted
steps_tick :: () {
    p:=*net_player; f:=*net_combat; cue,_u:=step_track(*own_steps,p,f,vehicle_seat(net_id,net_vehicle)); if net_watch return;
    if cue { walk_visit(net_patch,p.x,p.z,p.ground+p.y); step_sound(cue,surface_under(cast(float64)p.x+p.dx_error,p.ground,cast(float64)p.z+p.dz_error),p.crouch>0.5,step_shoe(f),.{p.x,p.ground,p.z},true); }
}
birds_at: float;
county_heard :: () {
    // The woods, the wind and the lakes
    e:=camera.position; u,v:=land_tile(e.x,e.z); k:=clamp(v,0,TILES-1)*TILES+clamp(u,0,TILES-1);
    woods:=clamp(cast(float)(tree_first[k+1]-tree_first[k])/40,0,1); inside:=roofed(from3(e)); part:float=ifx inside then 0.35 else 1;
    loop_ask(1,loop_wind,e,1,0.10*part,1,true); loop_ask(2,loop_forest,e,1,0.16*woods*part,1,true); loop_ask(3,loop_crickets,e,1,0.05*(1-woods)*part,1,true);
    for n:5..7 if n!=6 { t:=*towns[n]; d:=sqrt((e.x-t.x)*(e.x-t.x)+(e.z-t.z)*(e.z-t.z)); loop_ask(cast(u32)n,loop_water,e,1,0.14*clamp(1.15-d/t.r,0,1)*part,1,true); }    // Splitfin Lake and Loam Pond
    if time>birds_at { birds_at=time+fx_roll(3,11); if woods>0.1 { a:=fx_roll(0,6.28); play_at(snd_birds,e+Vector3.{cos(a)*25,9,sin(a)*25},70,0.45); } }
}
roof_when: float; roof_last: bool;
roofed :: (e:V3)->bool { if time<roof_when return roof_last; roof_when=time+0.3; roof_last=covered(e,.[0,6,0]); return roof_last; }

match_heard :: () {
    f:=*net_combat; if !net_id return; r:=*net_round_players[net_id-1]; phase:=ifx net_round.active then r.phase else 0;
    if phase!=told_phase { if phase==ROUND_LIVE && !net_round.training play_here(snd_start,0.5); told_phase=phase; told_waiting=false; }
    placed:=results_shown(); if placed && !told_placed play_here(ifx f.hp>0 then snd_win else snd_lose,0.55); told_placed=placed;
    if phase==ROUND_FORT || phase==ROUND_QUEUE loop_ask(8,loop_theme,camera.position,1,0.16,1,true);
    if phase>=ROUND_LIVE && !net_round.training {
        g:=round_public_zone(); if g.known { if told_waiting && !g.waiting play_here(snd_warning,0.5); told_waiting=g.waiting; }
        if round_exposed(*g,net_player.x,net_player.z) && !net_watch { loop_ask(9,loop_gas,camera.position,1,0.20,1,true); if f.hp>0 loop_ask(10,loop_breath,camera.position,1,0.22,1,true); }
    }
    if f.hp>0 && f.hp<25 && !net_watch loop_ask(10,loop_breath,camera.position,1,0.25,1,true);
    if action_pressed(.FIRE) && !pages_open() && !net_watch && f.hp>0 && !f.holstered && !f.frag_equipped && !f.glasses && !f.reload_ticks && !f.switch_ticks && !vehicle_seat(net_id,net_vehicle) { n:=gun_number(f.slot); if n>=1 && n<=CALIBERS && !f.magazine[n-1] play_here(snd_dry,0.4); }
    busy:=f.crate!=0 && f.crate_ticks!=0; if crate_busy && !busy && f.crate play_here(snd_crate,0.6); crate_busy=busy;
}
sounds_step :: () { events_step(); later_step(); things_heard(); county_heard(); match_heard(); loops_step(); }
