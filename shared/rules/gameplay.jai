// Shared weapon clocks and supplies. Peer packets contain actions only.
Game_Actions :: struct {
    trigger,reload,aim,bandage,kit,respawn,interact,equip_frag:bool;
    gel:bool; // procoagulant, only from the inventory
    inspect:bool;
    slot:u32; // cells 1 to 3, 4 for empty hands, or 6 for binoculars
}
Match_State :: struct { alive,winner:u32; elimination,started,finished,scavenge:bool; }
// One arc of the hit reticle: the bearing of what hurt, never where it is.
Hurt :: struct { yaw,power:float; left:u32; }
HURT_TICKS :: 180;
Fighter :: struct {
    stash:Inventory;
    hp:float=100;
    life:u32;
    frags:u32=1;
    frag_equipped,holstered:bool;
    throw_tick:u32;
    vest:float;
    helmet,helmet_hits,bleed,bleed_ticks,bleed_part:u32; // bleed_part counts pellets toward the next level
    slot:u32=1;
    // Each gun's own rounds and refire clock, then rounds by caliber.
    magazine:[GUNS]u32=.[30,6,30,6,5,7,7,15,1,1,1,0,0];
    reserve:[CALIBERS]u32=.[90,36,90,30,25,35,35,75];
    cooldown:[GUNS]u32;
    // What the three hotbar cells hold. A second copy of a gun counts its
    // own rounds. -1 uses the gun's magazine above.
    cells:[3]u32=.[1,2,3];
    cell_rounds:[3]s32=.[-1,-1,-1];
    cell_look:[3]u32;
    reload_ticks,switch_ticks,heal_ticks,shots,kills,deaths,dead_ticks:u32;
    crate,crate_ticks:u32; // supply crate under search, and the wait left
    bandages:u32=5;
    kits:u32=2;
    effects:[5]u32;
    start_x,start_z:float;
    aim,held,using_kit,using_gel:bool;
    // Crafting a batch, or tearing one item. crafting.jai
    work_left,work_recipe,work_count,work_item,work_entry,work_from:u32;
    notice:u32; // inventory_note: a counter, what happened, an item and how many
    // A queued reload or draw, and a click held for the next shell.
    queue_reload,reload_trigger,aimed_shot:bool;
    reload_stage,switch_queue:u32;
    throw_kind:u32; // item 16 plus this, when frag_equipped
    nock,arrow:u32; // chosen arrow from zero, and the last one shot from one
    sway,breath:u32;
    fire_ticks,cough:u32; // left to burn and to cough
    cough_time,inspect:u32; // one-based ticks into the cough and the inspection
    glasses:bool; // binoculars are up or carried in hand
    fly,god:bool; // noclip, and nothing hurts. debug.jai
    hurt:[5]Hurt; // newest first
    punch,strike:u32; // ticks left in a swing, and its number
    melee_hit:bool;   // this tick lands it
    arm:float; // raised hands, apart from the sights
    // Ticks since the last shot, the pump's lasting side step, spread seed,
    // and 0 for a released trigger, 1 for a press, 2 for one that fired.
    since:u32=600;
    drift:float;
    seed:u32=37;
    burst:u32; // 3 while a trigger held into a reload waits
    dry:u32;   // clicks on an empty gun with no reserve
    indoors:bool; // at the last shot, for the recorded room
    emote:s32; emote_tick:u32; // emotes.jai
}
// The ground a fall ended on lies ahead of the way it was going, or straight
// down, which is the lower arc.
hurt_fell :: (f:*Fighter,p:*Walker,amount:float) {
    side:=p.side; ahead:=p.forward; if side*side+ahead*ahead<1 { side=0; ahead= -1; }
    cs:=cast(float)cos_fn(p.yaw); sn:=cast(float)sin_fn(p.yaw);
    was:=f.hp; if f.hp<=0 f.hp=1; hurt_from(f,side*cs-ahead*sn,-ahead*cs-side*sn,amount); f.hp=was;
}
hurt_from :: (f:*Fighter,dx:float,dz:float,amount:float) {
    if f.hp<=0 || f.god || amount<=0 || dx*dx+dz*dz<0.00000001 return;
    last:=*f.hurt[0]; if last.left==HURT_TICKS { turn:=last.yaw-cast(float)atan2_fn(-dx,-dz); if turn*turn<0.01 { last.power=car_min(1,last.power+amount/100); return; } } // the pellets of one shell
    for < i:1..4 f.hurt[i]=f.hurt[i-1];
    f.hurt[0]=.{cast(float)atan2_fn(-dx,-dz),car_min(1,amount/100),HURT_TICKS};
}
// Light, moderate, heavy and severe. Severe drains like heavy and takes one
// more bandage.
BLEED_MOST :: 4;
bleed_period :: (level:u32)->u32 { if level>3 return 60; return (4-level)*60; }
wound_fighter :: (f:*Fighter,least:u32=1) {
    if f.god return;
    if !f.bleed { f.bleed_ticks=0; f.bleed_part=0; }
    if f.bleed<least f.bleed=least;
}
// Every bullet draws blood at once. A vest that holds leaves a light wound.
// Breaking a helmet or vest leaves at least a moderate one. Otherwise each
// bullet, or every fourth pellet, adds a level.
wound_bullet :: (f:*Fighter,pellet:bool,held:bool,broke:bool) {
    was:=f.bleed; wound_fighter(f); if held return;
    if pellet { f.bleed_part+=1; if f.bleed_part>=4 { f.bleed_part=0; if f.bleed<BLEED_MOST f.bleed+=1; } }
    else if was && was<BLEED_MOST f.bleed+=1;
    if broke wound_fighter(f,2);
}
// Weapon 0 is a fist, then gun numbers. Region 0 is legs, 1 torso or arms,
// 2 head. Arrows count from one. The owner wants a vest to stop every hit
// below the head, and buckshot in the legs to do half its damage.
PELLET_LEGS :: 0.5; PELLET_WEAR :: 0.32; // a full volley costs about 23 HP through fresh laminated
// Health as the display writes it. Below a half it reads 0, though only 0
// itself is death. In 32 bits .49999997 plus a half would already be 1.
hp_shown :: (hp:float)->int { return cast(int)(cast(float64)hp+0.5); }
fighter_hit :: (f:*Fighter,weapon:u32,region:int,distance:float,arrow:u32=0) {
    if f.hp<=0 || f.god return;
    amount:float=9; melee:=!weapon || gun_blade(weapon); held,broke:=false;
    if weapon {
        profile:=*gun_specs[weapon-1]; amount=profile.body;
        if arrow amount=ARROW_BODY[arrow-1];
        if region==2 && !melee {
            if !f.helmet || weapon==GUN_HUNT amount=profile.head;
            if f.helmet {
                if weapon==GUN_SG { f.helmet_hits+=1; amount=5; }
                if weapon!=GUN_SG || f.helmet_hits>=4 { f.helmet=0; f.helmet_hits=0; broke=true; }
            }
        }
        if weapon==GUN_SG && distance>5 {
            t:=(distance-5)/15; if t>1 t=1;
            amount-=amount*0.9*t;
        }
        if weapon==GUN_SG && region==0 amount*=PELLET_LEGS;
    }
    if region!=2 && f.vest>0 {
        if weapon==GUN_SG f.vest-=amount*PELLET_WEAR; else f.vest-=amount;
        held=f.vest>0; broke=!held;
        if broke { f.vest=0; if arrow wound_fighter(f,2); }
        if weapon==GUN_HUNT amount=35; else amount*=0.05;
    }
    if !melee && !arrow wound_bullet(f,weapon==GUN_SG,held,broke);
    f.hp-=amount;
    if f.hp<0 f.hp=0;
}
fighter_clock :: (f:*Fighter) {
    if f.hp<=0 { f.dead_ticks+=1; f.cough=0; f.cough_time=0; f.inspect=0; f.glasses=false; for *h:f.hurt h.*=.{}; return; }
    for *h:f.hurt if h.left { h.left-=1; if !h.left h.*=.{}; }
    if f.god { f.hp=100; f.bleed=0; f.fire_ticks=0; }
    if f.cough { f.cough-=1; if f.cough f.cough_time+=1; else f.cough_time=0; }
    // What a treatment gives back comes before what the wound takes. A severe
    // wound costs a point in the same tick as a bandage's first one, and killed
    // somebody at 0 shown whose bandage was already done.
    for *effect:f.effects if effect.* { effect.*-=1; if effect.*%60==0 f.hp+=1; }
    if f.bleed {
        f.bleed_ticks+=1;
        if f.bleed_ticks>=bleed_period(f.bleed) {
            f.bleed_ticks=0; f.hp-=1;
            if f.hp<=0 { f.hp=0; return; }
        }
    }
    if f.hp>100 f.hp=100;
}
// The clock never holds the trigger, spends ammunition or moves the aim.
INSPECT_TICKS :: 290; INSPECT_GLASSES :: 272;
fighter_inspect :: (f:*Fighter,p:*Walker,a:Game_Actions,firing:bool) {
    n:=gun_number(f.slot); rest:=gun_specs[n-1].interval; if rest<18 rest=18;
    can:=!f.holstered || (f.glasses && !p.prone); last:u32=INSPECT_TICKS; if f.glasses last=INSPECT_GLASSES;
    if firing || f.aim || !can || f.reload_ticks || f.queue_reload || f.since<rest || p.roll || p.stance_timer>0 || f.throw_tick || f.heal_ticks f.inspect=0;
    else if f.inspect f.inspect=ifx f.inspect<last then f.inspect+1 else cast(u32)0;
    else if a.inspect f.inspect=1;
}
// The hotbar and the reload key come before the stance and the jump.
fighter_pick :: (f:*Fighter,p:*Walker,a:Game_Actions)->Weapon_Pick {
    r:Weapon_Pick; if f.hp<=0 return r;
    gun_nock(f); if p.roll return r; // both hands on the ground
    if !f.holstered r.from=f.slot;
    plain:=!f.glasses && !f.frag_equipped; free:=plain && !f.switch_queue; busy:=hands_busy(p);
    r.drawn,r.switched=gun_select(f,p,a.slot,busy);
    if !f.holstered r.to=f.slot;
    plain=!f.glasses && !f.frag_equipped;
    r.direct=free && r.drawn && r.switched && plain; r.swap=r.direct && r.from && r.to;
    r.queued=r.switched && !r.drawn && plain && f.switch_queue!=6 &&
             !(f.switch_queue<4 && f.cells[f.switch_queue-1]>=16 && f.cells[f.switch_queue-1]<=19);
    r.delay=f.switch_ticks;
    // An empty gun drawn during treatment is loaded once that is done.
    if r.drawn { gun_nock(f); if !f.holstered && !f.magazine[gun_number(f.slot)-1] && !(walk_choices && f.heal_ticks) gun_reload(f,busy); }
    if a.reload gun_reload(f,busy);
    return r;
}
// The rest of a weapon tick in the order of simulation.lua: gun clocks, trigger.
fighter_actions :: (f:*Fighter,p:*Walker,m:Motion_Input,wanted:Game_Actions)->bool {
    return fighter_act(f,p,m,wanted,fighter_pick(f,p,wanted));
}
fighter_act :: (f:*Fighter,p:*Walker,m:Motion_Input,wanted:Game_Actions,pick:Weapon_Pick)->bool {
    if f.hp<=0 return false;
    a:=wanted; drawn:=pick.drawn;
    rising:=a.trigger && !f.held;
    f.held=a.trigger;
    if p.roll { blank:Game_Actions; a=blank; rising=false; } // both hands on the ground
    n:=gun_number(f.slot);
    // A trigger held through the last shot is not a new click. The gun in hand before a switch decides.
    pull:=rising || (a.trigger && pick.from==3 && (f.magazine[2] || !f.cooldown[2]));
    busy:=hands_busy(p);
    spent:=!f.holstered && !f.magazine[n-1] && f.cooldown[n-1];
    due:=gun_clock(f,p,a.aim,busy);
    if !a.trigger f.burst=0; else if !f.burst || (rising && walk_choices) f.burst=1; // a click on the tick a reload starts still counts
    sight_sway(f,p,m.sprint && !p.roll);
    if spent && !f.cooldown[n-1] && !f.reload_ticks && !(walk_choices && f.heal_ticks) gun_reload(f,busy);
    if !p.first_person && p.pitch>sight_limit(f,p) p.pitch=sight_limit(f,p);
    p.held=0; if !f.holstered p.held=n; if f.glasses p.held=GLASSES;
    fighter_inspect(f,p,a,a.trigger);
    f.melee_hit=false;
    if (!f.holstered && !gun_blade(n)) || p.stance_timer>0 || f.glasses f.punch=0; else f.melee_hit=melee_advance(f);
    // The owner asked that changing weapons does not end treatment.
    wrap:=a.bandage && medicine_ready(f,1); kit:=a.kit && medicine_ready(f,2);
    // The owner asked that aiming does not end it either.
    stopped:=a.trigger || (!walk_choices && a.aim) || a.reload || (!walk_choices && (a.slot || drawn)) || a.interact || m.jump || m.prone || p.takeoff || p.y!=0 || p.roll || f.punch;
    // The owner asked that treatment cuts a reload short, as a shot does.
    if walk_choices && (a.gel || wrap || kit) && !stopped && !f.work_left && !walk_fast(p) && (f.reload_ticks || f.queue_reload) gun_drop_reload(f);
    if stopped || (walk_fast(p) && f.heal_ticks) || f.reload_ticks || f.queue_reload {
        f.heal_ticks=0;
    } else {
        // The owner asked that a bandage and a kit each cut the other short.
        if walk_choices && f.heal_ticks && !f.using_gel && !a.gel && wrap!=kit && f.using_kit!=kit f.heal_ticks=0;
        if !f.heal_ticks && !f.work_left && (a.gel || wrap || kit) {
            f.using_gel=a.gel; f.using_kit=!a.gel && !wrap;
            f.heal_ticks=180; if f.using_kit f.heal_ticks=300; if a.gel f.heal_ticks=60;
            f.start_x=p.x; f.start_z=p.z;
        }
        if f.heal_ticks {
            dx:=p.x-f.start_x; dz:=p.z-f.start_z;
            if dx*dx+dz*dz>1 { f.heal_ticks=0; return false; }
            f.heal_ticks-=1;
            if !f.heal_ticks {
                f.bleed_ticks=0;
                if f.using_gel { f.using_gel=false; f.stash.counts[29]-=1; f.bleed=0; }
                else if f.using_kit {
                    f.kits-=1; f.bleed=0;
                    if !f.effects[4] f.effects[4]=3600;
                } else {
                    f.bandages-=1; if f.bleed f.bleed-=1;
                    for i:0..3 if !f.effects[i] { f.effects[i]=600; break; }
                }
                if walk_choices && !f.holstered && !f.magazine[n-1] gun_reload(f,busy);
            }
        }
    }
    // The owner asked that guns fire while lying down and getting up. Fists and blades still wait.
    steady:=walk_choices && !f.holstered && !gun_blade(n);
    if !(pull || due) || (walk_busy(p) && !steady) || f.frag_equipped || f.glasses return false;
    if f.holstered || gun_blade(n) {
        if !p.prone && !p.stance_timer && (walk_choices || p.crouch<0.2) && !p.y && (f.holstered || !f.switch_ticks) melee_start(f);
        return false;
    }
    return gun_fire(f,p,busy);
}
// game/simulation.lua. Consume the item once, release at its own tick and
// mask conflicting actions through the end of the 132-tick throw.
THROW_TICKS :: 132;
THROW_FUSE:[4]u32=.[180,0,300,60];
THROW_LIFE:[4]u32=.[0,900,900,1140]; // after it opens
THROW_RELEASE:[4]u32=.[44,51,44,44]; // frag, Molotov, gas and smoke
fighter_throw :: (f:*Fighter,p:*Walker,a:Game_Actions)->bool {
    if f.throw_tick>=THROW_TICKS f.throw_tick=0;
    // Free play inventory action g/16 selects the stack without replacing
    // a primary weapon. The last grenade leaves the character empty-handed.
    if !f.throw_tick && a.equip_frag && f.frags {
        f.holstered=true; f.frag_equipped=true; f.throw_kind=0;
        sight_reset(f,p); if !walk_choices f.heal_ticks=0;
        f.held=a.trigger;
    }
    item:=16+f.throw_kind;
    if f.throw_tick || (f.frag_equipped && a.trigger && !f.held && inventory_count(f,item) && !f.punch &&
                         !p.prone && !p.stance_timer && !p.roll && !f.reload_ticks) {
        if !f.throw_tick inventory_stack(f,item,inventory_count(f,item)-1);
        f.throw_tick+=1; f.held=a.trigger; p.held=0; f.heal_ticks=0;
        gun_clock(f,p,false,false); f.burst=0; f.breath=0;
        return true;
    }
    return false;
}
