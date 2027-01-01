// Weapons from game/arsenal.lua and their clocks from game/rifle.lua. Gun
// numbers are dense and start at one. Item IDs belong to the inventory.
GUN_AR :: 1; GUN_SG :: 2; GUN_AK47 :: 3; GUN_MAGNUM :: 4; GUN_HUNT :: 5; GUN_M1911 :: 6;
GUN_R380 :: 7; GUN_M9 :: 8; GUN_BOW :: 9; GUN_KNIFE :: 12; GUN_MACHETE :: 13;
GUNS :: 13; CALIBERS :: 8;
gun_items:[GUNS]u8=.[1,2,3,4,5,43,44,45,50,51,52,53,54];
// Intervals and reloads are the ticks that LÖVR's second clocks take. The
// last insertion of an empty magazine ends at load. The chamber follows.
Gun_Spec :: struct {
    capacity,reserve,box,interval,aim_interval,load,empty:u32;
    body,head,bloom,scale:float;       // damage, and hip cone in degrees
    aim_in,aim_out,arm_in,arm_out:float; // seconds
    zoom,hip,prone:float;              // magnification and chase camera arms
    arm:[3]float;                      // raised: standing, crouched, prone
    speed,y,z:float;                   // walking share, then the muzzle
    speed0,gravity,drag,life:float;    // projectile
    flight:u32;
}
gun_specs:[GUNS]Gun_Spec=.[
    .{30,90,30,8,8,168,186, 25,100,0.38,1,  0.266,0.266,0.266,0.266, 1.2,1.53,1.53,.[1,0.8,0.8], 0.35,0.104,0.757, 375,4.8,3.275,4,19002},
    .{6,36,6,45,45,48,27, 15,20,0,1,       0.266,0.266,0.266,0.266, 1.001,1.53,1.53,.[1.34,1.34,1.34], 0.35,0.053,0.742, 175,1,0.22,4,70040},
    .{30,90,30,10,10,234,252, 30,100,0.6,0.5,0.266,0.266,0.266,0.266, 1.2,1.53,1.53,.[1,1,1], 0.35,0.081,0.602, 375,4.8,3.275,4,70063},
    .{6,30,6,27,27,102,120, 30,100,0.28,1,  0.2,0.15,0.333,0.15, 1.2,1.53,1.53,.[1.34,1.34,1.34], 0.3185,0.097,0.256, 251,3,0.575,4,70047},
    .{5,25,5,108,108,144,162, 65,100,0.8,10,0.25,0.075,0.25,0.075, 3.4,1.53,1.53,.[0.93,0.93,0.83], 0.35,0.065,0.924, 659,3.25,3.575,4,70041},
    .{7,35,7,12,12,102,120, 25,100,0.28,1,  0.085,0.085,0.085,0.085, 1.2,1.53,1.53,.[1.34,1.34,1.34], 0.3185,0.073,0.188, 251,6,5.575,3,19000},
    .{7,35,7,9,9,102,120, 17,71,0.28,1,     0.15,0.15,0.175,0.15, 1,1.67,1,.[1.1,1.1,0.1], 0.3185,0.059,0.133, 375,8,6.575,4,70053},
    .{15,75,15,9,8,102,120, 18,67,0.28,1,   0.2,0.15,0.333,0.15, 1.2,1.53,1.53,.[1.34,1.34,1.34], 0.3185,0.074,0.172, 251,6,5.575,2,70055},
    .{1,0,0,21,21,60,60, 35,100,0.5,1,      1,0.5,1,0.8, 1.2,1.53,1.53,.[1.34,1.34,1.34], 0.35,0,0.4, 45,3.5,3,10,70038},
    .{1,0,0,21,21,60,60, 35,100,0.5,1,      1,0.5,1,0.8, 1.2,1.53,1.53,.[1.34,1.34,1.34], 0.35,0,0.4, 65,3.5,3,10,70046},
    .{1,0,0,21,21,60,60, 35,100,0.5,1,      1,0.5,1,0.8, 1.2,1.53,1.53,.[1.34,1.34,1.34], 0.35,0,0.4, 75,3,2.5,10,70054},
    .{0,0,0,30,30,60,60, 21,21,0,1,        0.266,0.266,0.266,0.266, 1,1.53,1.53,.[1.34,1.34,1.34], 1,0,0.4, 0,0,0,0,0},
    .{0,0,0,30,30,60,60, 25,25,0,1,        0.266,0.266,0.266,0.266, 1,1.53,1.53,.[1.34,1.34,1.34], 1,0,0.4, 0,0,0,0,0}
];
SHELL_TICKS :: 48; SHELL_CLOSE :: 27;
ARROW_BODY:[3]float=.[35,75,25];
gun_number :: (item:u32)->u32 {
    if item>=1 && item<=5 return item;
    if item>=43 && item<=45 return item-37;
    if item>=50 && item<=54 return item-41;
    return 0;
}
gun_bow :: (n:u32)->bool { return n>=9 && n<=11; }
gun_blade :: (n:u32)->bool { return n>=12; }
gun_pistol :: (n:u32)->bool { return n>=6 && n<=8; }
// Caliber number of an ammunition item, from one. Arrows are not calibers.
gun_caliber :: (item:u32)->u32 {
    if item>=6 && item<=10 return item-5;
    if item>=46 && item<=48 return item-40;
    return 0;
}
gun_ammo_item :: (n:u32)->u32 {
    if n<=5 return n+5;
    if n<=8 return n+40;
    return 55;
}
// One tick of a round's flight: its new velocity, and how far it went.
flight_step :: (gun:u32,v:*V3)->V3 {
    spec:=*gun_specs[gun-1];
    drag:= -spec.drag/(60*cast(float)sqrt_fn(v.*[0]*v.*[0]+v.*[1]*v.*[1]+v.*[2]*v.*[2]));
    x:=drag*v.*[0]; y:=drag*v.*[1]-spec.gravity/30; z:=drag*v.*[2];
    d:V3=.[(v.*[0]+0.5*x)/60,(v.*[1]+0.5*y)/60,(v.*[2]+0.5*z)/60];
    v.*[0]+=x; v.*[1]+=y; v.*[2]+=z;
    return d;
}
gun_spec :: (f:*Fighter)->*Gun_Spec { return *gun_specs[gun_number(f.slot)-1]; }
// The sight magnification of the weapon in hand, or one with empty hands.
weapon_zoom :: (f:*Fighter)->float {
    if f.holstered return 1;
    return gun_spec(f).zoom;
}
gun_quiver :: (f:*Fighter)->u32 {
    c:=*f.stash.counts; return cast(u32)c.*[55]+c.*[56]+c.*[57];
}
gun_reserve :: (f:*Fighter,n:u32)->u32 {
    if n<=CALIBERS return f.reserve[n-1];
    if gun_bow(n) return gun_quiver(f)-f.magazine[n-1];
    return 0;
}
// A nocked arrow stays in its stack until it is loosed.
gun_nock :: (f:*Fighter) {
    n:=gun_number(f.slot); if !gun_bow(n) return;
    total:=gun_quiver(f);
    if f.magazine[n-1]>total f.magazine[n-1]=total;
    if !total { gun_drop_reload(f); }
}
gun_drop_reload :: (f:*Fighter) {
    f.reload_ticks=0; f.reload_stage=0; f.reload_trigger=false; f.queue_reload=false;
}
RELOAD_START :: 1; RELOAD_LOOP :: 2; RELOAD_CLOSE :: 3; RELOAD_LOAD :: 4; RELOAD_EMPTY :: 5;
gun_reload_length :: (f:*Fighter)->u32 {
    if f.reload_stage==RELOAD_CLOSE return SHELL_CLOSE;
    if f.reload_stage && f.reload_stage<=RELOAD_LOOP return SHELL_TICKS;
    if f.reload_stage==RELOAD_EMPTY return gun_spec(f).empty;
    return gun_spec(f).load;
}
// The owner asked that a selection ends a reload at once. In the traces it
// waits until ammunition transfers.
gun_locked :: (f:*Fighter)->bool {
    if walk_choices || f.holstered || !f.reload_ticks return false;
    return f.reload_stage==RELOAD_START || f.reload_stage==RELOAD_LOAD ||
        (f.reload_stage==RELOAD_EMPTY && !f.magazine[gun_number(f.slot)-1]);
}
// The bolt, pump or action keeps the hands busy for the refire time, and so
// does a stance change. Asked before this tick's countdown.
gun_cycling :: (f:*Fighter,busy:bool)->bool {
    if busy return true;
    if f.holstered return false;
    n:=gun_number(f.slot); every:=gun_specs[n-1].interval; if f.aimed_shot every=gun_specs[n-1].aim_interval;
    return f.cooldown[n-1]>1 && f.since<every;
}
gun_reload :: (f:*Fighter,busy:bool) {
    n:=gun_number(f.slot); s:=*gun_specs[n-1];
    if f.holstered || f.reload_ticks || f.magazine[n-1]>=s.capacity || !gun_reserve(f,n) return;
    if f.switch_ticks || gun_cycling(f,busy) || (n==GUN_SG && f.cooldown[n-1]) { f.queue_reload=true; return; }
    f.queue_reload=false; f.burst=3;
    if n==GUN_SG f.reload_stage=RELOAD_START;
    else {
        f.reload_stage=RELOAD_LOAD; if !f.magazine[n-1] f.reload_stage=RELOAD_EMPTY;
        f.since=600;
    }
    f.reload_ticks=gun_reload_length(f);
}
// Drawing, holstering and throwing drop the sights and settle the gun.
sight_reset :: (f:*Fighter,p:*Walker) {
    f.aim=false; f.inspect=0; f.since=600; if f.burst>1 f.burst=1; f.breath=0; f.arm=0;
    gun_drop_reload(f);
    if p { p.zoom=0; p.kick_pitch=0; p.kick_yaw=0; }
}
gun_equip :: (f:*Fighter,p:*Walker,on:bool,item:u32) {
    if on!=f.holstered && (!on || item==f.slot) return;
    if on f.slot=item;
    f.holstered=!on;
    sight_reset(f,p);
}
cell_find :: (f:*Fighter,item:u32,native:=false)->u32 {
    for c:f.cells if c==item && (!native || f.cell_rounds[it_index]<0) return cast(u32)it_index+1;
    return 0;
}
// Cells 1 to 3, 4 for empty hands. A grenade held outside a cell is 5.
cell_active :: (f:*Fighter)->u32 {
    if f.glasses return 6;
    item:=f.slot; if f.frag_equipped item=16+f.throw_kind; else if f.holstered return 4;
    c:=cell_find(f,item,true);
    if c return c;
    return 5;
}
// Two copies of one gun keep separate rounds. The one in hand uses the
// normal magazine.
cell_activate :: (f:*Fighter,p:*Walker,c:u32) {
    item:=f.cells[c-1];
    if !item return;
    if item>=16 && item<=19 {
        gun_equip(f,p,false,0); f.frag_equipped=true; f.throw_kind=item-16;
        return;
    }
    f.frag_equipped=false;
    other:=cell_find(f,item,true);
    if other && other!=c {
        gun_equip(f,p,false,0);
        k:=gun_number(item)-1; mine:=f.cell_rounds[c-1];
        f.cell_rounds[other-1]=cast(s32)f.magazine[k]; f.magazine[k]=cast(u32)mine; f.cell_rounds[c-1]= -1;
    }
    gun_equip(f,p,true,item);
}
// The latest selection waits for the draw and the action.
gun_select :: (f:*Fighter,p:*Walker,want:u32,busy:bool)->drawn:bool,switched:bool {
    active:=cell_active(f);
    asked:=want!=0 && want!=active && want!=f.switch_queue && (want==4 || want==6 || (want<4 && f.cells[want-1])); if asked f.switch_queue=want;
    if !f.switch_queue || f.switch_ticks || gun_cycling(f,busy) || gun_locked(f) return false,asked;
    utility:=f.frag_equipped || f.glasses; next:=f.switch_queue; f.switch_queue=0;
    f.glasses=false; f.inspect=0; if f.holstered { f.arm=0; f.aim=false; if p p.zoom=0; } // no walker while a pickup draws
    if next==4 || next==6 { f.frag_equipped=false; gun_equip(f,p,false,0); }
    else cell_activate(f,p,next);
    f.switch_ticks=18;
    if active==4 f.switch_ticks=39;
    if next==4 f.switch_ticks=9;
    f.glasses=next==6;
    if utility || f.frag_equipped || f.glasses f.switch_ticks=30;
    return true,asked;
}
// Every clock of the gun in hand moves one tick. Returns true when a click
// made during a shell insertion is due.
gun_clock :: (f:*Fighter,p:*Walker,wanted:bool,busy:bool)->bool {
    n:=gun_number(f.slot); k:=n-1; s:=*gun_specs[k];
    if f.since<600 f.since+=1;
    if f.switch_ticks f.switch_ticks-=1;
    for *c:f.cooldown if c.* c.*-=1;
    sight_recover(f,p);
    if f.queue_reload && !f.cooldown[k] && !f.switch_ticks && !busy { f.queue_reload=false; gun_reload(f,busy); }
    if f.reload_ticks {
        f.reload_ticks-=1;
        if f.reload_stage<=RELOAD_CLOSE {
            if !f.reload_ticks {
                if f.reload_stage==RELOAD_CLOSE gun_drop_reload(f);
                else {
                    f.magazine[k]+=1; f.reserve[k]-=1;
                    f.reload_stage=RELOAD_LOOP;
                    if f.magazine[k]==s.capacity || !f.reserve[k] f.reload_stage=RELOAD_CLOSE;
                    f.reload_ticks=gun_reload_length(f);
                }
            }
        } else {
            if (f.reload_stage==RELOAD_LOAD && !f.reload_ticks) ||
               (f.reload_stage==RELOAD_EMPTY && !f.magazine[k] && f.reload_ticks==s.empty-s.load) {
                n_added:=s.capacity-f.magazine[k]; left:=gun_reserve(f,n);
                if left<n_added n_added=left;
                f.magazine[k]+=n_added; if n<=CALIBERS f.reserve[k]-=n_added;
                // Stowing a fresh magazine cannot skip the chamber time.
                if f.cooldown[k]<f.reload_ticks f.cooldown[k]=f.reload_ticks;
            }
            if !f.reload_ticks gun_drop_reload(f);
        }
    }
    sight_raise(f,p,wanted);
    if f.reload_trigger && (f.reload_stage==RELOAD_LOOP || f.reload_stage==RELOAD_CLOSE) && gun_reload_length(f)-f.reload_ticks>=2 {
        f.reload_trigger=false; return true;
    }
    return false;
}
// The tick's fire request. True when a round leaves the gun.
gun_fire :: (f:*Fighter,p:*Walker,busy:bool)->bool {
    // The owner asked that a gun fires as soon as it is in hand. The delay of a
    // switch is left for reloads and for the next switch.
    if f.holstered || (f.switch_ticks && !walk_choices) return false;
    n:=gun_number(f.slot); k:=n-1; s:=*gun_specs[k];
    if n==GUN_SG && f.magazine[k] && !f.cooldown[k] {
        // The shells already in the tube can be shot at any time.
        if !walk_choices && f.reload_ticks && (f.reload_stage==RELOAD_START || f.reload_trigger) { f.reload_trigger=true; return false; }
        gun_drop_reload(f);
    }
    // Only a fresh press drops a magazine reload.
    if f.reload_stage>=RELOAD_LOAD && f.magazine[k] && !f.cooldown[k] && f.burst==1 gun_drop_reload(f);
    if f.reload_ticks return false;
    if !f.magazine[k] && gun_reserve(f,n) { gun_reload(f,busy); return false; }
    if f.cooldown[k] || gun_blade(n) return false;
    f.aimed_shot=p.zoom>0.7;
    if !f.magazine[k] { f.cooldown[k]=8; if !gun_bow(n) f.dry+=1; return false; }
    f.magazine[k]-=1; f.shots+=1;
    f.cooldown[k]=s.interval; if f.aimed_shot f.cooldown[k]=s.aim_interval;
    f.indoors=walk_indoors(p);
    sight_fire(f,p);
    if gun_bow(n) {
        for i:0..2 {
            kind:=(f.nock+cast(u32)i)%3;
            if f.stash.counts[55+kind] { f.stash.counts[55+kind]-=1; f.arrow=kind+1; break; }
        }
        gun_nock(f);
    }
    return true;
}
