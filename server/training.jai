// Training: one endless session with the rules and the loot of a match, and
// without gas, bombs, an airfield or an end. Every life starts on foot and armed
// in the middle of the first town, a short run from somebody else.
// What was taken, moved or wrecked returns while nobody is close enough to
// see it happen.
TRAINING_SLOTS :: 64;             // leaves the host's memory to the match
TRAINING_LOOT :: 5*60*60;         // ticks a pickup stays gone
TRAINING_LOOT_NEAR :: 64.0;       // loot is drawn to 48 m
TRAINING_DROP :: 3*60*60;         // dropped items and bags, at least. Every death leaves a full one
TRAINING_CAR :: 5*60*60;          // an unused car, and a wreck
TRAINING_CAR_NEAR :: 200.0;       // from the car and from its parking place
training_west,training_east,training_north,training_south:float; // the middle of the first town
TRAINING_APART :: 30.0;           // from any other living player, while there is room
TRAINING_REACH :: 70.0;           // from the one a new life starts near
TRAINING_AGE :: 7*24*3600*60;     // an empty server this old starts afresh
training_on:bool;
training_seed:int;
training_took:[65536]u32;         // when each pickup was taken
training_drop_id,training_drop_at:[NET_DROPS]u32;
training_car_used:[VEHICLES]u32;  // when a car off its place was last in use
training_word,training_car:int;   // where the slow sweeps are

training_open :: () {
    training_seed=random_int(1,0x3fffffff); training_spot_count=0;
    t:=*towns[0]; training_west=t.x-160; training_east=t.x+160; training_north=t.z-120; training_south=t.z+120;
}
training_near :: (x:float,z:float,r:float)->bool {
    for *p:server_peers if p.session && p.fighter.hp>0 && car_square(p.player.x-x)+car_square(p.player.z-z)<r*r return true;
    return false;
}
// The owner's choice: everybody starts ready to fight, with every weapon and
// all ammunition. The admin backpack, a military one without a weight limit,
// comes first. Then three guns in hand, the others in the pack, three helmets,
// a vest and medicine.
TRAINING_ROUNDS :: 600; TRAINING_ARROWS :: 60; TRAINING_THROWN :: 10; // of each kind
training_arm :: (f:*Fighter) {
    if free_on { free_arm(f); return; }
    for Stored_Item.[.{13,1},.{1,1},.{2,1},.{3,1},.{11,1},.{11,1},.{11,1},.{15,1},.{21,5},.{22,3}] // item and count
        if !inventory_give(f,it.item,it.condition,0) puts("Training loadout does not fit");
    for item:u32.[4,5,50,51,52] if !inventory_give(f,item,1,0,to=TO_PACK) puts("Training loadout does not fit");
    for *f.reserve { it.*=ifx it_index<5 then cast(u32)TRAINING_ROUNDS else 0; } for item:u32.[1,2,3] { k:=gun_number(item)-1; f.magazine[k]=gun_specs[k].capacity; }
    for 55..57 inventory_stack(f,cast(u32)it,TRAINING_ARROWS);
    for 16..19 if !inventory_give(f,cast(u32)it,TRAINING_THROWN,0,to=TO_PACK) puts("Training loadout does not fit");
    f.slot=1; f.holstered=false; f.switch_queue=0; f.switch_ticks=0; gun_drop_reload(f); f.notice=0;
}
// Somebody on foot downtown to start near, or nobody.
training_rival :: (id:u32)->*Walker {
    found:*Walker; n:=0;
    for *p:server_peers if p.session && it_index+1!=id && p.fighter.hp>0 && !vehicle_seated(cast(u32)it_index+1) {
        q:=*p.player; if q.x<training_west || q.x>training_east || q.z<training_north || q.z>training_south continue;
        n+=1; if round_roll(*training_seed)*cast(float64)n<1 found=q; // each is as likely
    }
    return found;
}
// Rays of sight are the slow part of a new life, so each one has a few to spend.
training_hidden :: (x:float64,y:float64,z:float64,rays:*int)->bool {
    for *p:server_peers if p.session && p.fighter.hp>0 && car_square(p.player.x-cast(float)x)+car_square(p.player.z-cast(float)z)<100*100 {
        rays.*-=1;
        if strike_clear(.[p.player.x,p.player.ground+p.player.y+1.6,p.player.z],.[cast(float)x,cast(float)y+1.3,cast(float)z]) return false;
    }
    return true;
}
// Places on the street or in a yard with walls about, never on a roof. The server finds one a
// tick until it has enough, so nobody's death has to wait for the search.
TRAINING_SPOTS :: 256; TRAINING_RAYS :: 16;
training_spots:[TRAINING_SPOTS][2]float; training_spot_count:int;
training_survey :: () {
    if training_spot_count==TRAINING_SPOTS || !training_seed return;
    net_patch=*server_coast_patches[0]; walk_body_count=0; // seldom anybody's, and it only caches what is around
    ok,x,y,z:=round_place(training_west+round_roll(*training_seed)*(training_east-training_west),training_north+round_roll(*training_seed)*(training_south-training_north));
    if !ok || y>=round_terrain(x,z)+0.6 || x<training_west || x>training_east || z<training_north || z>training_south return;
    shut:=0; // of eight ways, how many end at a wall within 40 m
    for 0..7 { a:=D_PI*cast(float64)it/4; if !strike_clear(.[cast(float)x,cast(float)y+1.3,cast(float)z],.[cast(float)(x+40*cos_fn(a)),cast(float)y+1.6,cast(float)(z+40*sin_fn(a))]) shut+=1; }
    if shut<4 return;
    training_spots[training_spot_count]=.[cast(float)x,cast(float)z]; training_spot_count+=1;
}
// A new life, or a new player.
training_deploy :: (peer:*Net_Peer,id:u32) {
    c:=*net_round_players[id-1]; kept:=c.*; c.*=.{}; c.phase=ROUND_LIVE; c.kills=kept.kills;
    training_arm(*peer.fighter); peer.fighter.hp=0; rival:=training_rival(id); // not in their own way
    for 1..64 if training_spot_count<32 training_survey(); // only right after the server starts
    net_patch=server_patch(id-1); walk_body_count=0; s:Round_Spot; y:float64; ok:=false; rays:=TRAINING_RAYS;
    // Near the rival and out of sight, then near the rival, then away from everybody, then anywhere.
    for wish:0..3 {
        first:=cast(int)(round_roll(*training_seed)*cast(float64)training_spot_count);
        for i:0..training_spot_count-1 {
            at:=training_spots[(first+i)%training_spot_count];
            if wish<2 && rival { d:=car_square(at[0]-rival.x)+car_square(at[1]-rival.z); if d<TRAINING_APART*TRAINING_APART || d>TRAINING_REACH*TRAINING_REACH continue; }
            if wish<3 && training_near(at[0],at[1],TRAINING_APART+3) continue;
            if !wish { if rays<=0 break; if !training_hidden(at[0],round_terrain(at[0],at[1]),at[1],*rays) continue; }
            x,z:float64; ok,x,y,z=round_place(at[0],at[1]); // something may stand there by now
            if ok && y<round_terrain(x,z)+0.6 && (wish==3 || !training_near(cast(float)x,cast(float)z,TRAINING_APART)) { s=.{x,z,x,z-50}; break wish; }
            ok=false;
        }
    }
    if !ok { s=.{towns[0].x,towns[0].z,towns[0].x,towns[0].z-50}; ok,s.x,y,s.z=round_place(s.x,s.z); if !ok y=round_terrain(s.x,s.z); }
    round_release(peer,c,s,y,0,s.focus_x,s.focus_z); peer.player.pitch=-0.07;
    peer.player.yaw=cast(float)(2*D_PI*round_roll(*training_seed)-D_PI);
    if rival peer.player.yaw=cast(float)atan2_fn(cast(float64)peer.player.x-rival.x,cast(float64)peer.player.z-rival.z); // towards the fight
    c.heading=peer.player.yaw; peer.fighter.hp=100;
}
training_step :: () {
    training_survey();
    sessions:=0; for *p:server_peers if p.session sessions+=1;
    if !sessions { if net_round.initial round_reset(); return; } // the last one out leaves a new world
    net_round.initial=1; net_round.remain=cast(u32)sessions; // the HUD counts everyone here, also while they are dead
    for *c:net_round_players if c.grace && !c.chute c.grace-=1;
    // Everything taken is looked at about once a second.
    for 1..32 {
        w:=training_word; training_word=(training_word+1)%field_taken.count; if !field_taken[w] continue;
        for bit:0..31 if (field_taken[w]>>cast(u32)bit)&1 {
            i:=w*32+bit; d:=*field_drops[i];
            if server_clock-training_took[i]>=TRAINING_LOOT && !training_near(d.x,d.z,TRAINING_LOOT_NEAR) field_taken[w]&=~(cast(u32)1<<cast(u32)bit);
        }
    }
    training_drops();
    for 1..8 { training_car=training_car%(VEHICLES-1)+1; training_car_step(training_car); }
}
training_drops :: () {
    oldest:= -1; free:=0;
    for *d:net_drops {
        i:=it_index; if !d.id { free+=1; training_drop_id[i]=0; continue; }
        if d.id!=training_drop_id[i] { training_drop_id[i]=d.id; training_drop_at[i]=server_clock; }
        age:=server_clock-training_drop_at[i];
        if age>=2*TRAINING_DROP || (age>=TRAINING_DROP && !training_near(d.x,d.z,TRAINING_LOOT_NEAR)) { training_drop_clear(i); free+=1; continue; }
        if oldest<0 || age>server_clock-training_drop_at[oldest] oldest=i;
    }
    room:=0; for *e:net_bags if !e.bag room+=1;
    if oldest>=0 && (free<64 || room<1024) training_drop_clear(oldest); // never full, whatever happens
}
training_drop_clear :: (i:int) {
    id:=net_drops[i].id; for *e:net_bags if e.bag==id e.*=.{};
    net_drops[i]=.{}; net_drop_items[i]=0; net_drop_condition[i]=0; training_drop_id[i]=0;
}
training_car_step :: (id:int) {
    c:=*net_vehicles[id]; row:=id-1-CAR_LOOSE; if row<0 || !c.kind return;
    if fleet_parked(id) { training_car_used[id]=0; return; }
    if c.damage>=100000 { if c.wreck_ticks<TRAINING_CAR return; }
    else {
        used:=vehicle_moving(c) || !training_car_used[id]; for c.occupants if it used=true;
        if used { training_car_used[id]=server_clock; return; }
        if server_clock-training_car_used[id]<TRAINING_CAR return;
    }
    r:=*park_rows[row];
    if training_near(c.x,c.z,TRAINING_CAR_NEAR) || training_near(r.x,r.z,TRAINING_CAR_NEAR) return;
    if fleet_overlaps(id,cast(int)r.kind,r.x,r.y,r.z,r.angle) return; // another car stands there
    fleet_park(row); cargo_select(id); cargo_reset(); vehicle_select(0);
    training_car_used[id]=0; car_upended[id]=0; car_contacts[id]=.{}; car_moment_count[id]=0;
}
// Tell everyone who fell this tick, and to whom.
training_finish :: () {
    for *p:server_peers if p.session && p.fighter.hp<=0 && p.fighter.dead_ticks==1 {
        c:=*net_round_players[it_index]; id:=cast(u32)it_index+1; if !c.reason c.reason=CAUSE_WORLD;
        killer:=c.killer; if killer && !server_peers[killer-1].session killer=0;
        if killer && killer!=id {
            net_round_players[killer-1].kills+=1;
            k:=*server_peers[killer-1].fighter; if k.hp>0 k.hp=100; // the owner's choice. Wounds stay
        }
        award:u32; if killer && round_head[it_index] award=FEED_HEAD;
        tell:Round_Feed=.{killer=killer,victim=id,cause=c.reason,award=award}; round_assist(*tell); round_tell(tell);
    }
}
