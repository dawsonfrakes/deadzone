// The supply drop: what only the server does.

// The crate in reach shows its contents. Taking them waits for the search.
supply_within :: (p:*Walker)->u32 {
    for *d:net_drops if d.id && net_drop_items[it_index]==SUPPLY_ITEM && loot_near(p,d) return d.id;
    return 0xffffffff;
}
supply_patch:Walk_Patch;
supply_next,supply_seed:u32;
supply_bombed:int;
supply_reset :: () {
    supply_next=SUPPLY_FIRST;
    supply_bombed=0; supply_seed=net_round.seed+1; net_round.supply_tick=0;
    supply_gone_count=0; supply_count=0; supply_scan=.{};
}
supply_dry :: (x:float64,y:float64,z:float64)->bool {
    if y==WALK_NONE return false;
    d:=y-round_terrain(x,z); if d>0.45 || d< -0.45 return false;
    tag:=surface_under(x,y,z); return tag>=1 && tag<=3; // concrete, grass, dirt
}
supply_level :: (x:float64,z:float64)->float64 {
    top:=round_terrain(x,z); round_visit(x,z,top+30);
    return round_landing(x,z,top+45,false);
}
// The footprint and standing access from each side. Roofs, overhangs,
// steep ledges, water, fences and blocked reach are refused.
supply_clear :: (x:float64,z:float64)->float64 {
    if supply_lid(x,z,2)!=WALK_NONE return WALK_NONE;
    h:=supply_level(x,z);
    if !supply_dry(x,h,z) return WALK_NONE;
    for *q:server_peers if q.session && q.fighter.hp>0 {
        dx:=x-q.player.x; dz:=z-q.player.z; if dx*dx+dz*dz<2.25 return WALK_NONE;
    }
    sides:=[2]float64.[.[SUPPLY_X,SUPPLY_Z],.[-SUPPLY_X,SUPPLY_Z],.[SUPPLY_X,-SUPPLY_Z],.[-SUPPLY_X,-SUPPLY_Z],
        .[1.3,0],.[-1.3,0],.[0,1.4],.[0,-1.4]];
    for o:sides {
        a:=x+o[0]; b:=z+o[1]; y:=supply_level(a,b);
        if !supply_dry(a,y,b) || y-h>0.16 || h-y>0.16 return WALK_NONE;
        eye:V3=.[cast(float)a,cast(float)(y+1.35),cast(float)b];
        if covered(eye,.[cast(float)(x-a),cast(float)(h+0.32-y-1.35),cast(float)(z-b)]) return WALK_NONE;
    }
    return h;
}
// Spirals out from a point. A slice of the 97 tries costs up to .4 ms each.
supply_ground :: (x:float64,z:float64,from:int=0,upto:int=96)->bool,float,float,float {
    net_patch=*supply_patch;
    at:Walker; at.x=cast(float)x; at.z=cast(float)z; walk_body_count=0;
    for *q:server_peers if q.session && q.fighter.hp>0 walk_body_near(*at,*q.player,70);
    for i:from..upto {
        d:=0.68*cast(float64)i;
        a:=x+d*cos_fn(cast(float64)i*2.4); b:=z+d*sin_fn(cast(float64)i*2.4);
        y:=supply_clear(a,b); if y!=WALK_NONE return true,cast(float)a,cast(float)y,cast(float)b;
    }
    return false,0,0,0;
}
supply_roll :: ()->float {
    supply_seed=cast(u32)(cast(int)supply_seed*48271%2147483647); return cast(float)supply_seed/2147483647;
}
// Half of the crates carry the hunting rifle and half the AR-15.
supply_deliver :: (x:float,y:float,z:float,roll:float)->bool {
    rifle:=roll<0.5; n:=0;
    add :: (n:*int,item:u32,count:u32) { bag_pending[n.*]=.{0,item,count,0}; n.*+=1; }
    if rifle { add(*n,5,1); add(*n,13,1); add(*n,10,20); add(*n,24,1); add(*n,15,1); add(*n,22,1); add(*n,2,1); add(*n,7,10); add(*n,30,1); }
    else     { add(*n,1,1); add(*n,13,1); add(*n,6,90);  add(*n,24,1); add(*n,13,1); add(*n,4,1); add(*n,9,21); }
    if !bag_publish(.{x,y+0.003,z,0,0,0},n) return false;
    for d:net_drops if d.id==net_drop_id { net_drop_items[it_index]=SUPPLY_ITEM; break; }
    supply_index();
    return true;
}
// The search for a place runs in slices over the ticks before the plane.
SUPPLY_SLICE :: 7; SUPPLY_LEAD :: 2*97/SUPPLY_SLICE+2;
Supply_Scan :: struct { active,found:bool; at:int; x,z,back_x,back_z:float64; place:V3; }
supply_scan:Supply_Scan;
supply_plan :: (tick:u32) {
    zone:=round_public_zone();
    angle:=cast(float64)tick*0.07+cast(float64)net_round.seed;
    x,z,tr:float64=0; radius:float64=72;
    if zone.known { x=zone.tx; z=zone.tz; tr=zone.tr; radius=0.4*tr; if radius>180 radius=180; }
    for *q:server_peers if q.session && q.fighter.hp>0 {
        dx:=cast(float64)q.player.x-x; dz:=cast(float64)q.player.z-z;
        if zone.known && dx*dx+dz*dz>=(tr-radius)*(tr-radius) continue;
        x=q.player.x; z=q.player.z; break;
    }
    supply_scan=.{true,false,0,x+cos_fn(angle)*radius,z+sin_fn(angle)*radius,x,z,.[0,0,0]};
}
supply_start :: (tick:u32) {
    s:=*supply_scan; if !s.active supply_plan(supply_next);
    if !s.found && s.at<2*97 {
        first:=s.at%97; last:=first+SUPPLY_SLICE-1; if last>96 last=96;
        x:=s.x; z:=s.z; if s.at>=97 { x=s.back_x; z=s.back_z; }
        ok,a,b,c:=supply_ground(x,z,first,last); s.at+=last-first+1;
        if ok { s.found=true; s.place=.[a,b,c]; }
    }
    if tick<supply_next return;
    if s.found {
        net_round.supply_x=s.place[0]; net_round.supply_y=s.place[1]; net_round.supply_z=s.place[2]; net_round.supply_tick=server_clock;
        supply_bombed=0; supply_next=tick+SUPPLY_INTERVAL; s.active=false; puts("Round delivery");
    } else if s.at>=2*97 { supply_next=tick+300; s.active=false; }
}
// tick counts from deployment, on through the results.
supply_step :: (tick:u32) {
    r:=*net_round;
    if r.phase==ROUND_LIVE && tick+SUPPLY_LEAD>=supply_next supply_start(tick);
    if !r.supply_tick return;
    age:=cast(int)(server_clock-r.supply_tick);
    if age==SUPPLY_TOUCH {
        // Vehicles and players may have moved under the canopy.
        ok,x,y,z:=supply_ground(r.supply_x,r.supply_z);
        if !ok { r.supply_tick=0; supply_next=tick+300; return; }
        r.supply_x=x; r.supply_y=y; r.supply_z=z;
        if supply_deliver(x,y,z,supply_roll()) puts("Round crate");
    }
    if supply_bombed<SUPPLY_BOMBS && age>=supply_impact(supply_bombed) {
        u,v:=supply_bomb(supply_bombed); supply_bombed+=1;
        x:=r.supply_x+u; z:=r.supply_z+v; y:=r.supply_y;
        net_patch=*supply_patch; walk_body_count=0;
        h:=supply_level(x,z); if h==WALK_NONE h=net_floor(x,z,y+8);
        if h!=WALK_NONE y=cast(float)h;
        prop_blast(.[x,y+0.12,z],100);
        for *q:server_peers if q.session && q.fighter.hp<=0 {
            c:=*net_round_players[it_index]; if !c.place && !c.reason c.reason=CAUSE_BOMB;
        }
        if supply_bombed==SUPPLY_BOMBS puts("Round bombs");
    }
}
