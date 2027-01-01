//
// What one hears: shots, steps, cars, fires and the county itself. Also turns what the server tells into effects.
//

Sound_Kind :: struct { first:s32; takes:s32; }      // takes of one thing lie in sound_list
sound_list: [640] s32; sound_list_count: int; sound_last: [640] s32;    // by `first`: the take that was heard last
sound_bank :: (name:string,takes:int=0)->Sound_Kind {
    k:Sound_Kind; k.first=cast(s32)sound_list_count; takes_most:=max(takes,1);
    for 1..takes_most {
        s:=find_sound(ifx takes then tprint("%_%",name,it) else name); if s<=0 || sound_list_count>=sound_list.count continue;
        sound_list[sound_list_count]=s; sound_list_count+=1; k.takes+=1;
    }
    if !k.takes print("There is no sound named %\n",name);
    return k;
}
// Never the same take twice in a row
sound_take :: (k:Sound_Kind)->s32 {
    if k.takes<=0 return 0; if k.takes==1 return sound_list[k.first];
    i:=cast(s32)fx_roll(0,cast(float)k.takes-1.001); if i>=sound_last[k.first] i+=1; sound_last[k.first]=i; return sound_list[k.first+i];
}

// The recordings have the loudness they are meant to have beside each other, and the curves here say what is left of it from
// afar. The engine has one of its own, which is flat as long as something is near compared to its reach.
SOUND_FLAT :: 13.0;
sound_cube :: (d:float,reach:float)->float { if d>=reach return 0; f:=1-d/reach; return f*f*f; }
play_level :: (k:Sound_Kind,at:Vector3,volume:float,pitch:float=1) {
    if volume<0.004 return; s:=sound_take(k); if s>0 start_sound_at(s,at,max(40,length(at-camera.position)*SOUND_FLAT),volume,pitch*fx_roll(0.97,1.03),false);
}
// In the air of the county
play_at :: (k:Sound_Kind,at:Vector3,reach:float,volume:float=1,pitch:float=1) { play_level(k,at,volume*sound_cube(length(at-camera.position),reach),pitch); }
// At one's own ears
play_here :: (k:Sound_Kind,volume:float=1,pitch:float=1) { s:=sound_take(k); if s>0 start_sound(s,volume,pitch*fx_roll(0.98,1.02),false); }
sound_near :: (name:string,at:Vector3,reach:float,volume:float,pitch:float) { s:=find_sound(name); if s>0 start_sound_at(s,at,reach*3,volume*sound_cube(length(at-camera.position),reach),pitch,false); }

// Later, because sound takes its time, or hands do
Later :: struct { k:Sound_Kind; at:Vector3; when,volume,pitch:float; here:bool; }
laters: [128] Later; later_count: int;
play_later :: (k:Sound_Kind,at:Vector3,wait:float,volume:float,pitch:float=1,here:=false) { if later_count<laters.count && volume>=0.004 { laters[later_count]=.{k,at,time+wait,volume,pitch,here}; later_count+=1; } }
later_step :: () { i:=0; while i<later_count { l:=laters[i]; if time<l.when { i+=1; continue; } later_count-=1; laters[i]=laters[later_count]; if l.here play_here(l.k,l.volume,l.pitch); else play_level(l.k,l.at,l.volume,l.pitch); } }
cents :: (c:float)->float { return pow(2,c/1200); }

// A shot is several sounds at once: the report, the works of the gun, what hangs in the air or in the room, a thump one feels
// more than hears, the case on the floor, and from afar another report.
Gun_Sounds :: struct { fire,far,mech,tail,room,out,seat,rack:Sound_Kind; own:float=0.78; }
gun_sounds: [14] Gun_Sounds;
snd_run,snd_walk: [6] Sound_Kind;      // road, grass, dirt, wood, metal, water
snd_impact: [6] Sound_Kind;            // stone, dirt, wood, metal, water, car
snd_crash: [3] Sound_Kind;             // light, medium, heavy
snd_thump,snd_brass,snd_blast,snd_blast_car,snd_blast_far,snd_debris,snd_bolt,snd_pump,snd_shell,snd_dry,snd_pin,snd_bounce,snd_bottle,snd_by,snd_crate,snd_draw: Sound_Kind;
snd_equip_long,snd_equip_small,snd_holster,snd_punch,snd_punch_self,snd_swing,snd_blade,snd_arrow,snd_arrow_flesh: Sound_Kind;
snd_body,snd_head,snd_helmet,snd_helmet_break,snd_vest,snd_vest_break,snd_self,snd_hurt,snd_death,snd_land_hard,snd_land_soft,snd_cough,snd_bandage,snd_medkit: Sound_Kind;
snd_ammo,snd_gun,snd_pack,snd_cloth,snd_zip,snd_chute,snd_open,snd_close,snd_fence,snd_glass,snd_wood,snd_metal,snd_car_door,snd_starter,snd_car_off: Sound_Kind;
snd_warning,snd_start,snd_win,snd_lose,snd_birds,snd_bomb: Sound_Kind;
sounds_open :: () {
    long:=string.["rifle","shotgun","heavy","magnum","hunting"];
    for name,i:long {
        g:=*gun_sounds[i+1]; g.fire=sound_bank(tprint("%_fire",name),ifx i==4 then 3 else 4); g.far=sound_bank(tprint("%_far",name),2); g.own=float.[0.78,0.65,0.78,0.98,0.90][i];
        if i!=3 { g.mech=sound_bank(tprint("%_mech",name),2); g.tail=sound_bank(tprint("%_tail",name),2); g.room=sound_bank(tprint("%_room",name),2); }
        if i!=1 { g.out=sound_bank(tprint("%_mag_out",name)); g.seat=sound_bank(tprint("%_mag_in",name)); g.rack=sound_bank(tprint("%_rack",name)); }
    }
    small:=string.["pistol_a","pistol_b","pistol_c"]; out:=sound_bank("pistol_mag_out"); seat:=sound_bank("pistol_mag_in"); rack:=sound_bank("pistol_rack");
    for name,i:small { g:=*gun_sounds[i+6]; g.fire=sound_bank(tprint("%_fire",name),3); g.far=gun_sounds[GUN_MAGNUM].far; g.out=out; g.seat=seat; g.rack=rack; g.own=ifx i==2 then 0.32 else 0.42; }
    bow:=sound_bank("bow_fire",3); for i:9..11 { gun_sounds[i].fire=bow; gun_sounds[i].own=0.37; }
    floors:=string.["road","grass","dirt","wood","metal","water"]; for floors { snd_run[it_index]=sound_bank(tprint("run_%",it),5); snd_walk[it_index]=sound_bank(tprint("walk_%",it),3); }
    hits:=string.["stone","dirt","wood","metal","water","car"]; for hits snd_impact[it_index]=sound_bank(tprint("impact_%",it),ifx it_index==4 then 3 else 4);
    crashes:=string.["light","medium","heavy"]; for crashes snd_crash[it_index]=sound_bank(tprint("crash_%",it),2);
    snd_thump=sound_bank("bass_thump"); snd_brass=sound_bank("brass_drop",3); snd_blast=sound_bank("explosion",3); snd_blast_car=sound_bank("explosion_car",2); snd_blast_far=sound_bank("explosion_far",2); snd_debris=sound_bank("debris",2);
    snd_bolt=sound_bank("bolt"); snd_pump=sound_bank("pump",2); snd_shell=sound_bank("shell_in",3); snd_dry=sound_bank("dry_fire",1); snd_pin=sound_bank("pin"); snd_bounce=sound_bank("frag_bounce",2); snd_bottle=sound_bank("molotov_break",2); snd_by=sound_bank("bullet_by"); snd_crate=sound_bank("crate_open",1); snd_draw=sound_bank("bow_draw",2);
    snd_equip_long=sound_bank("equip_long",2); snd_equip_small=sound_bank("equip_small",2); snd_holster=sound_bank("holster",2); snd_punch=sound_bank("punch_hit",3); snd_punch_self=sound_bank("punch_self",2); snd_swing=sound_bank("swing",3); snd_blade=sound_bank("blade_hit",2); snd_arrow=sound_bank("arrow_hit",3); snd_arrow_flesh=sound_bank("arrow_flesh",2);
    snd_body=sound_bank("hit_body",3); snd_head=sound_bank("hit_head",3); snd_helmet=sound_bank("hit_helmet",2); snd_helmet_break=sound_bank("break_helmet",2); snd_vest=sound_bank("hit_vest",2); snd_vest_break=sound_bank("break_vest",2); snd_self=sound_bank("hit_self",4);
    snd_hurt=sound_bank("hurt",4); snd_death=sound_bank("death",3); snd_land_hard=sound_bank("land_hard",2); snd_land_soft=sound_bank("land_soft",2); snd_cough=sound_bank("cough",3); snd_bandage=sound_bank("bandage"); snd_medkit=sound_bank("medkit");
    snd_ammo=sound_bank("pickup_ammo",2); snd_gun=sound_bank("pickup_gun",2); snd_pack=sound_bank("pickup_pack",2); snd_cloth=sound_bank("pickup_cloth",2); snd_zip=sound_bank("zip");
    snd_chute=sound_bank("chute_open"); snd_open=sound_bank("door_open",2); snd_close=sound_bank("door_close",2); snd_fence=sound_bank("fence_rattle"); snd_glass=sound_bank("glass_break",3); snd_wood=sound_bank("wood_break",3); snd_metal=sound_bank("metal_hit",2);
    snd_car_door=sound_bank("car_door",2); snd_starter=sound_bank("car_start"); snd_car_off=sound_bank("car_off");
    snd_warning=sound_bank("gas_warning"); snd_start=sound_bank("round_start"); snd_win=sound_bank("round_win"); snd_lose=sound_bank("round_lose"); snd_birds=sound_bank("birds",5); snd_bomb=sound_bank("bomb_fall");
    loops_open();
}

//
// Loops that follow something. Whoever wants one asks again in every picture, and what nobody asked for fades away.
//

Loop :: struct { key:u32; id:int; volume,pitch:float; asked,here:bool; }
loops: [64] Loop;
loop_idle,loop_rev: [5] s32;           // by the kind of car
loop_road,loop_dirt,loop_skid,loop_siren,loop_horn,loop_fire,loop_gas,loop_smoke,loop_plane,loop_chute,loop_wind,loop_forest,loop_crickets,loop_water,loop_breath,loop_theme: s32;
loops_open :: () {
    names:=string.["","car","offroad","pickup","atv"]; for i:1..4 { loop_idle[i]=find_sound(tprint("%_idle_loop",names[i])); loop_rev[i]=find_sound(tprint("%_rev_loop",names[i])); }
    loop_road=find_sound("roll_road_loop"); loop_dirt=find_sound("roll_dirt_loop");
    loop_skid=find_sound("skid_loop"); loop_siren=find_sound("siren_loop"); loop_horn=find_sound("horn"); loop_fire=find_sound("fire_loop"); loop_gas=find_sound("gas_loop"); loop_smoke=find_sound("smoke_loop"); loop_plane=find_sound("plane_loop"); loop_chute=find_sound("chute_wind_loop");
    loop_wind=find_sound("wind_loop"); loop_forest=find_sound("forest_loop"); loop_crickets=find_sound("crickets_loop"); loop_water=find_sound("water_loop"); loop_breath=find_sound("breath_loop"); loop_theme=find_sound("theme");
}
loop_ask :: (key:u32,sound:s32,at:Vector3,reach:float,loud:float,pitch:float=1,here:=false) {
    volume:=loud; if !here volume*=sound_cube(length(at-camera.position),reach); if sound<=0 || volume<0.004 return; empty:*Loop;
    for *l:loops { if l.id && l.key==key { l.asked=true; l.volume+=(volume-l.volume)*min(1,delta*8); l.pitch=pitch; if !change_sound(l.id,l.volume,pitch) { l.id=0; return; } if !l.here move_sound(l.id,at); return; } if !l.id empty=l; }
    if !empty return; id:=ifx here then start_sound(sound,0.01,pitch,true) else start_sound_at(sound,at,reach*SOUND_FLAT,0.01,pitch,true); if id empty.*=.{key,id,0.01,pitch,true,here};
}
loops_step :: () { for *l:loops if l.id { if !l.asked { stop_sound(l.id,0.25); l.*=.{}; } l.asked=false; } }

step_bank    :: (surface:int)->int { rows:=u8.[0,0,1,2,3,4,4,4,4,4,5,5,3]; return cast(int)rows[clamp(surface,0,12)]; }
surface_bank :: (surface:int)->int { rows:=u8.[0,0,1,1,2,3,3,3,3,3,4,4,2]; return cast(int)rows[clamp(surface,0,12)]; }
step_sound :: (cue:int,surface:int,low:bool,shoe:int,at:Vector3,own:bool) {
    shoes:=float.[1,0.72,0.5,0.45]; quiet:=shoes[clamp(shoe,0,3)]; if low quiet*=0.5; bank:=step_bank(surface);
    if cue==STEP_LAND { k:=ifx low || shoe>1 then snd_land_soft else snd_land_hard; if own play_here(k,0.5); else play_at(k,at,40,0.6); }
    run:=cue!=STEP_WALK && !low; k:=ifx run then snd_run[bank] else snd_walk[bank]; volume:=quiet*ifx run then 0.38 else 0.5;
    if own play_here(k,volume*0.9); else play_at(k,at,40,volume*1.3);
}

// Loudness of a report in the distance: the near recording goes, and another one comes
shot_near :: (d:float)->float { f:=clamp((139.7-d)/133,0,1); return 0.65*f*f*f; }
shot_far  :: (d:float)->float { if d<90 return 0.58*clamp((d-25)/65,0,1); if d<350 return 0.58-0.32*(d-90)/260; return 0.26*clamp((500-d)/150,0,1); }
shot_sound :: (gun:int,at:Vector3,own:bool) {
    if gun<1 || gun>11 return; g:=*gun_sounds[gun]; d:=length(at-camera.position); bow:=gun>=9; inside:=roofed(from3(camera.position));
    if own {
        play_here(g.fire,g.own); if bow return; play_here(g.mech,g.own*0.8); play_here(snd_thump,ifx gun>=GUN_MAGNUM && gun!=GUN_HUNT then 0.25 else 0.5); play_here(ifx inside then g.room else g.tail,g.own);
        if gun!=GUN_MAGNUM && gun!=GUN_HUNT play_later(snd_brass,at,fx_roll(0.42,0.6),0.5,1,true);
        return;
    }
    if bow { play_at(g.fire,at,45,0.5); return; }
    wait:=d/343; play_later(g.fire,at,wait,shot_near(d)*ifx gun>=6 then 0.7 else 1.0); play_later(g.far,at,wait,shot_far(d)*ifx gun>=6 then 0.6 else 1.0);
    play_at(g.mech,at,15,0.65); play_at(snd_thump,at,50,0.5); play_later(ifx inside then g.room else g.tail,at,wait,0.75*sound_cube(d,294)); if d<6 play_later(snd_brass,at,0.5,0.45*(1-d/6));
}
// The parts of a reload, at the same moments as in the movements of the hands
reload_heard :: (a:*Act,was:float,at:Vector3,own:bool) {
    n:=cast(int)a.gun; if n<1 || n>11 return; g:=*gun_sounds[n]; long:=max(1,cast(float)a.reload_length); now:=a.reload;
    at_tick :: (t:float,was:float,now:float)->bool { return was<t && now>=t; }
    if gun_bow(a.gun) { if at_tick(max(1,long*0.05),was,now) hand_sound(snd_draw,at,own,0.5); return; }
    if n==GUN_SG { if a.stage==RELOAD_CLOSE { if at_tick(12,was,now) hand_sound(snd_pump,at,own,0.6); } else if at_tick(ifx a.stage==RELOAD_START then 35.0 else 27.0,was,now) hand_sound(snd_shell,at,own,0.8); return; }
    marks:=float.[0.12,0.49,0.81]; if n==GUN_AR || n==GUN_AK47 marks=.[0.07,0.58,0.81];
    if at_tick(max(1,long*marks[0]),was,now) hand_sound(g.out,at,own,0.5); if at_tick(long*marks[1],was,now) hand_sound(g.seat,at,own,0.55); if a.stage==RELOAD_EMPTY && at_tick(long*marks[2],was,now) hand_sound(g.rack,at,own,0.55);
}

//
// What changed about somebody since the last picture
//

Heard :: struct { life,shots,stage,heal,throw_kind,seat,gun:u32; reload,throw_tick,punch,chute,cough:float; alive,known:bool; seen:float; }
heard_people: [NET_SLOTS+1] Heard;
person_heard :: (id:u32,a:*Act,p:*Walker,own:bool) {
    h:=*heard_people[id]; at:=Vector3.{p.x,p.ground+p.y+1.4-0.5*p.crouch-p.flat,p.z}; fresh:=!h.known || h.life!=a.life || time-h.seen>0.6;
    if !fresh {
        if a.alive && a.shots!=h.shots && a.gun && !a.throwing {
            way:=Vector3.{-sin(p.yaw)*cos(p.pitch),sin(p.pitch),-cos(p.yaw)*cos(p.pitch)}; muzzle:=to3(body_hands[id]); if length(muzzle-at)>3 muzzle=at+way*0.5; fx_shot(id,a.gun,muzzle,way,own);
            shot_sound(cast(int)a.gun,at,own);
            if a.gun==GUN_HUNT { play_later(snd_bolt,at,25/60.0,ifx own then 0.5 else 0.5*sound_cube(length(at-camera.position),25),1,own); } if a.gun==GUN_SG play_later(snd_pump,at,20/60.0,ifx own then 0.6 else 0.6*sound_cube(length(at-camera.position),25),1,own);
        }
        if a.reloading && a.gun reload_heard(a,ifx h.stage!=a.stage || a.reload+2<h.reload then 0.0 else h.reload,at,own);
        if a.gun!=h.gun && !a.seat { if a.gun hand_sound(ifx hand_family(a.gun)==FAMILY_LONG then snd_equip_long else snd_equip_small,at,own,0.8); else hand_sound(snd_holster,at,own,0.8); }
        if a.throwing && h.throw_tick<=0 hand_sound(snd_pin,at,own,0.5);
        if a.heal && !h.heal hand_sound(ifx a.heal==2 then snd_medkit else snd_bandage,at,own,0.5);
        if a.punch>0 && a.strike { starts:=cast(float)STRIKES[a.strike-1].hit-6; if h.punch<starts && a.punch>=starts hand_sound(snd_swing,at,own,1); }
        if a.seat!=h.seat play_at(snd_car_door,at,45,0.5);
        if a.chute>0 && h.chute<=0 { if own play_here(snd_chute,0.5); else play_at(snd_chute,at,80,0.6); }
        if a.cough_left>0 && h.cough<=0 hand_sound(snd_cough,at,own,0.6);
        if !a.alive && h.alive { play_at(snd_death,at,50,0.6); fx_flesh(at); }
    }
    h.*=.{a.life,a.shots,a.stage,a.heal,a.throw_kind,a.seat,a.gun,ifx a.reloading then max(a.reload,0.01) else 0.0,ifx a.throwing then max(a.throw_tick,0.01) else 0.0,a.punch,a.chute,a.cough_left,a.alive,true,time};
    if a.chute>0 && !a.land && a.alive loop_ask(70000+id,loop_chute,at,ifx own then 1000.0 else 40.0,ifx own then 0.30 else 0.25,1,own);
}
hand_sound :: (k:Sound_Kind,at:Vector3,own:bool,volume:float) { if own play_here(k,volume); else play_at(k,at,25,volume); }

//
// What the server tells, in its order and when the picture has come to it
//

told_sounds,told_direct,told_blasts,told_loot,told_breaks: u32; told_known: bool; told_phase: u32; told_waiting: bool; told_placed: bool;
by_rows: [128] u32;
door_heard: [NET_DOORS] u32;
hit_mark :: (cue:int) { if time>=hit_until hit_until=time+0.15; hit_head=cue==3 || cue==4 || cue==6; }
// What tells a shooter where it went
hit_sound :: (tag:int)->Sound_Kind,float,float {
    if tag==2 return snd_vest,0.34,0; if tag==3 return snd_head,0.34,-50; if tag==4 return snd_helmet,0.37,0; if tag==5 return snd_vest_break,0.38,0; if tag==6 return snd_helmet_break,0.37,150;
    return snd_body,0.35,350;
}
events_forget :: () {
    told_sounds=net_sound_count; told_direct=net_sound_count; told_blasts=net_explosion_count; told_loot=net_loot_count; told_breaks=net_break_count; told_known=true;
    for *h:heard_people h.*=.{}; for *d:door_heard d.*=0; for i:0..net_door_count-1 door_heard[i]=net_doors[i].serial; effects_forget(); later_count=0;
}
events_step :: () {
    if !told_known || told_sounds>net_sound_count || told_blasts>net_explosion_count || told_breaks>net_break_count || told_loot>net_loot_count { events_forget(); return; }
    if net_sound_count-told_direct>NET_SOUNDS told_direct=net_sound_count-NET_SOUNDS; if net_sound_count-told_sounds>NET_SOUNDS told_sounds=net_sound_count-NET_SOUNDS;
    while told_direct<net_sound_count { // what one did oneself does not wait
        e:=*net_sounds[told_direct%NET_SOUNDS]; told_direct+=1; if e.owner!=net_id continue;
        if e.kind==SOUND_HIT { hit_mark(e.tag); k,volume,tune:=hit_sound(cast(int)e.tag); play_here(k,volume,cents(tune)); }
        if e.kind==SOUND_CONTACT && (e.flags&1) hit_mark(ifx e.flags&8 then 3 else 1);
    }
    while told_sounds<net_sound_count {
        e:=*net_sounds[told_sounds%NET_SOUNDS]; if view_count && view_past<cast(float64)e.tick break; told_sounds+=1; if view_count && view_past-cast(float64)e.tick>24 continue;
        at:=Vector3.{e.x,e.y,e.z}; up:=Vector3.{cast(float)e.normal[0]/127,cast(float)e.normal[1]/127,cast(float)e.normal[2]/127}; flat:=length(up)<0.5; if !flat up=normalize(up);
        if e.kind=={
            case SOUND_STEP; if e.owner!=net_id step_sound(cast(int)(e.flags&3)+1,e.tag,(e.flags&4)!=0,cast(int)(e.flags>>3)&3,at,false);
            case SOUND_IMPACT;
                car:=(e.flags&1)!=0; k:=snd_impact[ifx car then 5 else surface_bank(e.tag)]; d:=length(at-camera.position);
                if (e.flags&8) && !car play_at(snd_arrow,at,40,0.5); else play_level(k,at,(ifx e.flags&2 then 0.16 else 0.32)*clamp((45-d)/30,0,1)); if !flat fx_impact(ifx car then 5 else cast(int)e.tag,e.flags,at,up,e.key);
            case SOUND_HIT;
                flesh:=e.tag==1 || e.tag==3; if flesh fx_flesh(at);
                if e.victim==net_id { if flesh { play_here(snd_self,0.5); play_here(snd_hurt,0.35); } else { k,volume,tune:=hit_sound(cast(int)e.tag); play_here(k,volume,cents(tune-350)); play_here(snd_self,0.36); } }
                else if e.owner!=net_id play_at(ifx e.flags&8 then snd_arrow_flesh else snd_body,at,40,0.3);
            case SOUND_CRASH; if e.tag==4 { play_at(snd_body,at,75,0.5,0.75); play_at(snd_crash[0],at,75,0.3); } else play_at(snd_crash[clamp(cast(int)e.tag-1,0,2)],at,90,0.5);
            case SOUND_CONTACT;
                blade:=(e.flags&2)!=0;
                if e.flags&1 { if e.victim==net_id { play_here(ifx blade then snd_blade else snd_punch_self,0.5); play_here(snd_hurt,0.35); } else play_at(ifx blade then snd_blade else snd_punch,at,40,0.5); if blade fx_flesh(at); }
                else { bank:=ifx e.tag==13 then 5 else surface_bank(e.tag); if blade play_at(snd_impact[bank],at,30,0.22,1.2); else play_at(snd_punch,at,30,0.3,0.9); if !flat fx_impact(ifx e.tag==13 then 5 else cast(int)e.tag,16,at,up,0); }
            case SOUND_MEDICAL; if e.owner!=net_id play_at(snd_cloth,at,30,0.6);
        }
    }
    if net_explosion_count-told_blasts>64 told_blasts=net_explosion_count-64;
    while told_blasts<net_explosion_count {
        b:=net_explosions[told_blasts%64]; if view_count && view_past<cast(float64)b.tick break; told_blasts+=1; if view_count && view_past-cast(float64)b.tick>90 continue;
        at:=Vector3.{b.x,b.y,b.z}; d:=length(at-camera.position); fx_blast(at,b.kind==2,false); wait:=d/343; play_later(ifx b.kind==2 then snd_blast_car else snd_blast,at,wait,0.9*sound_cube(d,420)); play_later(snd_blast_far,at,wait,0.7*clamp((d-60)/120,0,1)*sound_cube(d,2200)); play_later(snd_debris,at,wait+0.35,0.35*sound_cube(d,90));
        if b.kind==2 { nearest:*Vehicle_Frame; for i:0..view_car_count-1 { c:=*view_cars[i]; if length(Vector3.{c.x,c.y,c.z}-at)<4 nearest=c; } if nearest fx_pieces(nearest.kind,.[b.x,b.y,b.z]); }
    }
    while told_breaks<net_break_count {
        b:=*net_break_events[told_breaks]; told_breaks+=1; at:=Vector3.{b.x,b.y,b.z}; pane:=b.key>=PLACES; cover:u32; if !pane cover=cast(u32)cover_table.kind[b.key];
        mid:=at; if !pane { p:=*places[b.key]; mid=.{p.x,p.y+0.7,p.z}; }
        fx_broken(mid,cover,pane); if pane play_at(snd_glass,at,60,0.5); else if cover==5 play_at(snd_fence,mid,60,0.5); else if cover==6 || cover==1 play_at(snd_metal,mid,70,0.4); else play_at(snd_wood,mid,70,0.4);
        for *m:fx_marks if m.key && m.key==b.key+1 m.born=0;
    }
    if net_loot_count-told_loot>32 told_loot=net_loot_count-32;
    while told_loot<net_loot_count { e:=*net_loot_events[told_loot%32]; told_loot+=1; at:=Vector3.{e.x,e.y,e.z}; if e.kind==3 play_at(snd_bounce,at,45,0.5); else if e.owner==net_id play_here(pick_sound(net_loot_items[(told_loot-1)%32]),0.7); else play_at(snd_cloth,at,12,0.6); }
    for i:0..net_door_count-1 { d:=*net_doors[i]; if d.serial==door_heard[i] continue; old:=door_heard[i]; door_heard[i]=d.serial; if d.serial+40<net_door_serial && !old continue; panel:=solid_panel_lookup[d.key]; if panel { p:=*solid_panels[panel-1]; play_at(ifx d.open then snd_open else snd_close,.{p.base[0],p.base[1]+1,p.base[2]},35,0.45); } }
    // A bullet that passes one's head
    for *r:net_rounds { if r.arrow || by_rows[it_index]==r.tick || !r.weapon continue; age:=round_age(r,0); if age<1 continue; p,_v:=round_at_age(r,age); q,_w:=round_at_age(r,max(age-2,0)); d:=camera.position-to3(q); way:=to3(p)-to3(q); t:=clamp(dot(d,way)/max(dot(way,way),0.001),0,1); if length(d-way*t)<4 && length(camera.position-Vector3.{r.x,r.y,r.z})>12 { by_rows[it_index]=r.tick; play_at(snd_by,to3(q)+way*t,20,0.8); } }
}

pick_sound :: (item:u32)->Sound_Kind {
    for gun_items if cast(u32)it==item return snd_gun; if (item>=6 && item<=10) || (item>=46 && item<=48) return snd_ammo; if item==12 || item==13 || item==24 return snd_pack; return snd_cloth;
}
molotovs: [64] u32;
things_heard :: () {
    _a,b,_f:=view_pair();
    if b for i:0..cast(int)b.frag_count-1 { g:=*b.frags[i]; if !g.phase continue; at:=Vector3.{g.x,g.y,g.z}; key:=80000+g.serial%5000; if g.kind==1 && molotovs[g.serial%64]!=g.serial { molotovs[g.serial%64]=g.serial; if g.age<60 play_at(snd_bottle,at,90,0.6); } loop_ask(key,ifx g.kind==1 then loop_fire else ifx g.kind==2 then loop_gas else loop_smoke,at,60,0.7*clamp((cast(float)THROW_LIFE[g.kind]-cast(float)g.age)/120,0,1)); }
    for i:0..view_car_count-1 {
        c:=*view_cars[i]; at:=Vector3.{c.x,c.y+0.6,c.z}; if length(at-camera.position)>230 continue; key:=10000+cast(u32)c.id*8;
        if c.damage>=100000 { if c.wreck_ticks<6*60 loop_ask(key+6,loop_fire,at,60,0.8); continue; }
        if c.damage>=80000 loop_ask(key+6,loop_fire,at,45,0.6);
        if c.occupants[0] && !c.engine_off && c.tank>0 && !c.starter && !c.hotwire {
            // The idle gives way to the works, whose pitch follows the revolutions
            turns:=clamp(c.rpm,0,1.1); high:=clamp((turns-0.14)/0.8,0,1); power:=0.6+0.4*clamp(walk_abs(c.throttle),0,1); far:=ifx c.kind==CAR_ATV then 140.0 else 180.0;
            loop_ask(key,loop_idle[c.kind],at,70,0.8*clamp(1-high*2.2,0,1),0.95+high*0.6); loop_ask(key+1,loop_rev[c.kind],at,far,0.34*clamp(high*4,0,1)*(0.7+0.3*high)*power,0.55+1.15*high);
        }
        fast:=clamp(walk_abs(c.speed)/28,0,1); if !c.air && fast>0.05 loop_ask(key+7,ifx car_on_road(c) then loop_road else loop_dirt,at,70,0.32*fast,0.7+0.5*fast);
        runs:=c.occupants[0]!=0 && !c.engine_off && c.tank>0; if car_ran[c.id] && !runs play_at(snd_car_off,at,50,0.5); car_ran[c.id]=runs;
        if c.skid loop_ask(key+3,loop_skid,at,100,0.28); if c.siren loop_ask(key+4,loop_siren,at,260,0.4); if c.horn loop_ask(key+5,loop_horn,at,170,0.45); if c.starter && c.starter%90==1 && !starter_heard[c.id] { starter_heard[c.id]=true; play_at(snd_starter,at,50,0.6); } else if !c.starter starter_heard[c.id]=false;
    }
    age:=supply_age(); if age>=0 {
        flying,height,along:=supply_plane(age); if flying loop_ask(90001,loop_plane,.{net_round.supply_x,net_round.supply_y+height,net_round.supply_z+along},1100,1);
        drop:=age>=cast(float64)(supply_impact(0)-240) && age<SUPPLY_OVER; if drop && !bombs_heard play_at(snd_bomb,.{net_round.supply_x,net_round.supply_y+40,net_round.supply_z},500,0.9); bombs_heard=drop;
    }
}
// What is under the wheels, looked at now and then
car_road: [VEHICLES] bool; car_road_at: [VEHICLES] float; car_ran: [VEHICLES] bool;
car_on_road :: (c:*Vehicle_Frame)->bool {
    if time<car_road_at[c.id] return car_road[c.id]; car_road_at[c.id]=time+0.4+fx_roll(0,0.2); tag:=0;
    if length(Vector3.{c.x,c.y,c.z}-camera.position)<70 { walk_world=*sound_patch; walk_visit(walk_world,c.x,c.z,c.y+0.5); tag=surface_under(c.x,c.y,c.z); walk_world=net_patch; }
    car_road[c.id]=tag==1 || (tag>=4 && tag<=9); return car_road[c.id];
}
sound_patch: Walk_Patch;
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
