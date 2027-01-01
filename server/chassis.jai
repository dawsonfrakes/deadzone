// Vehicle damage on the authority. game/vehiclehealth.lua.
chassis_normal :: (c:*Vehicle_Frame,face:*Chassis_Face,d:V3)->V3 {
    u:=prop_sub(face.b,face.a); v:=prop_sub(face.c,face.a);
    n:=frag_unit(.[u[1]*v[2]-u[2]*v[1],u[2]*v[0]-u[0]*v[2],u[0]*v[1]-u[1]*v[0]]);
    if prop_dot(n,d)>0 { for *k:n k.*= -k.*; }
    x,y,z:=vehicle_offset(c,n[0],n[1],n[2]);
    return .[x-c.x,y-c.y,z-c.z];
}
// Nearest vehicle along a segment.
chassis_contact :: (start:V3,delta:V3,normal:*V3=null)->float,*Vehicle_Frame {
    best:float=1; hit:*Vehicle_Frame; face:*Chassis_Face; reach:float=4; if shot_seen reach=19;
    for i:0..fleet_count-1 {
        c:=*net_vehicles[fleet_ids[i]];
        if c.id==shot_car || c.damage>=100000 || walk_abs(start[0]-c.x)>reach+walk_abs(delta[0]) ||
           walk_abs(start[2]-c.z)>reach+walk_abs(delta[2]) continue;
        f:*Chassis_Face; t:float;
        ok:=false; was,next:Vehicle_Frame; if shot_seen ok,was,next=car_then(c.id,shot_seen);
        if ok t=chassis_ray(*was,start,delta,*f,*next); else t=chassis_ray(c,start,delta,*f);
        if t<best { best=t; hit=c; face=f; }
    }
    if normal && face normal.*=chassis_normal(hit,face,prop_sub(chassis_local(hit,prop_add(start,delta,1)),chassis_local(hit,start)));
    return best,hit;
}
// Who answers for a blast: whoever fired, threw or drove what set it off. One
// that sets off another passes it on. The session tells a newcomer in the slot.
Blame :: struct { owner,cause:u32; session:u64; }
blast_by:Blame; // of the shot or blast being resolved
blame :: (owner:u32,cause:u32)->Blame { b:Blame; b.owner=owner; b.cause=cause; if owner b.session=server_peers[owner-1].session; return b; }
blame_shot :: (r:*Flying_Round)->Blame {
    b:Blame; if !r || !r.owner || !r.weapon return b;
    b.owner=r.owner; b.cause=round_weapon_cause[r.weapon-1]; b.session=r.session; return b;
}
// A damaged car remembers who last shot or blasted it, until it is gone when
// it burns and for the 30 seconds of an assist when it does not.
car_from:[VEHICLES]Blame; car_from_tick:[VEHICLES]u32;
// Mark the vehicle destroyed and release its occupants before the blast.
// Return true only for the transition, so a chain cannot detonate it twice.
chassis_hit :: (c:*Vehicle_Frame,amount:u32)->bool {
    if !c.kind || c.damage>=100000 return false;
    fleet_wake(c);
    if !c.damage || (c.damage<80000 && server_clock-car_from_tick[c.id]>30*60) car_from[c.id]=.{};
    if blast_by.owner { car_from[c.id]=blast_by; car_from_tick[c.id]=server_clock; }
    if c.damage<80000 && c.damage+amount>=80000 c.burn=0;
    c.damage+=amount;
    if c.damage<100000 return false;
    c.damage=100000; c.speed=0; c.lateral=0; c.boost=false;
    c.horn=false; c.siren=false; c.engine_off=1; c.rpm=0; c.wreck_ticks=0; c.bailed=0;
    saved:=walk_world;
    for id:c.occupants if id {
        p:=*server_peers[id-1].player; w:=server_patch(id-1);
        walk_visit(w,p.x,p.z,p.ground);
        p.ground=cast(float)walk_height(p.x,p.z,p.ground,walk_ground(p.x,p.z,p.ground)); p.y=0;
        vehicle_release(id,c); bag_wreck[id-1]=c.id; // if the blast kills them, their things burst out with the rest
    }
    walk_world=saved;
    return true;
}
// Which of the four blasts, and the number that seeds it.
chassis_mark :: (c:*Vehicle_Frame)->u32 { return (cast(u32)c.kind) | ((cast(u32)c.id)<<8); }
chassis_explode :: (c:*Vehicle_Frame) { prop_blast(.[c.x,c.y,c.z],100,2,chassis_mark(c),car_from[c.id]); }
chassis_shot :: (c:*Vehicle_Frame,weapon:u32,distance:float,by:Blame=.{}) {
    damage:=u32.[2500,0,2900,8000,8000,2500,1700,1800,0,0,0,0,0];
    amount:=damage[weapon-1];
    if weapon==GUN_SG amount=cast(u32)(0.5+1400-1200*car_range((distance-1)/11,0,1));
    blast_by=by; gone:=chassis_hit(c,amount); blast_by=.{}; if gone chassis_explode(c);
}
// Lost normal speed. Glancing contact and holding the throttle against a
// wall cost little.
server_vehicle_crash :: (c:*Vehicle_Frame,speed:float) {
    sound_crash(c.x,c.y,c.z,speed);
    driver:=c.occupants[0]; if !driver && car_drivers[c.id].id && server_peers[car_drivers[c.id].id-1].session==car_drivers[c.id].session driver=car_drivers[c.id].id;
    whole:=c.damage<80000; gone:=chassis_hit(c,cast(u32)(40*(speed*speed-16)+0.5));
    // Nobody shot it, so whoever crashed it answers for the fire and the blast.
    if whole && c.damage>=80000 && driver && !car_from[c.id].owner car_from[c.id]=blame(driver,CAUSE_VEHICLE);
    if gone chassis_explode(c);
}
// Only committed movement on the authority can injure someone. Bits mark
// players still touching a hull that already hit them.
car_contacts:[VEHICLES]Net_Set;
// Whoever drove a car last answers for it while it rolls on without them.
Car_Driver :: struct { id:u32; session:u64; }
car_drivers:[VEHICLES]Car_Driver;
server_car_strike :: (c:*Car,x:float64,floor_y:float64,z:float64,a:float64,vx:float64,vz:float64) {
    if !car_authority return;
    driver:=*car_drivers[c.id]; wheel:=net_vehicles[c.id].occupants[0];
    if wheel driver.*=.{wheel,server_peers[wheel-1].session};
    touching:Net_Set;
    for *peer:server_peers {
        id:=cast(u32)it_index+1;
        if !peer.session || peer.fighter.hp<=0 || vehicle_seated(id) continue;
        p:=*peer.player; dx:=p.x-x; dz:=p.z-z;
        if dx*dx+dz*dz>16 continue;
        feet:=cast(float64)p.ground+p.y; u,v:=car_into(a,dx,dz);
        if feet>=floor_y+c.k.roof || feet+walk_height_of(p)<=floor_y || d_abs(u)>=c.k.width+0.26 || d_abs(v)>=c.k.length+0.26 continue;
        // Someone standing on the car rides over nothing.
        top:=walk_roof_of(*net_vehicles[c.id],p.x,p.z); if top==WALK_NONE top=floor_y+c.k.roof;
        if feet>=top-0.04 continue;
        if set_has(*car_contacts[c.id],it_index) { set_add(*touching,it_index); continue; }
        speed:=d_sqrt(vx*vx+vz*vz);
        if speed<1 || fort_peace() || peer.fighter.god continue;
        set_add(*touching,it_index);
        loss:=cast(int)(0.65*speed*speed+0.5); if loss>100 loss=100;
        if loss<1 continue;
        sound_run_over(p);
        owner:=driver.id; if owner && server_peers[owner-1].session!=driver.session owner=0;
        round_harm(id,owner,car_min(peer.fighter.hp,cast(float)loss));
        peer.fighter.hp=car_max(0,peer.fighter.hp-cast(float)loss);
        hurt_from(*peer.fighter,cast(float)-dx,cast(float)-dz,cast(float)loss);
        if peer.fighter.hp<=0 round_credit(id,owner,CAUSE_VEHICLE);
    }
    car_contacts[c.id]=touching;
}
// Nobody is hurt by cars before the match.
fort_peace :: ()->bool { return net_round.active!=0 && !training_on && (net_round.phase==ROUND_QUEUE || net_round.phase==ROUND_FORT); }
// Fire, overturned damage and wreck clocks, once per world tick.
car_upended:[VEHICLES]u32;
chassis_clock :: () {
    for i:0..fleet_count-1 {
        c:=*net_vehicles[fleet_ids[i]]; id:=cast(int)c.id;
        if c.damage>=100000 { if c.wreck_ticks<0xfffffffe c.wreck_ticks+=1; continue; }
        if fleet_parked(id) continue;
        if c.air==2 && car_cos(c.pitch)*car_cos(c.roll)<= -0.3 {
            car_upended[id]+=1;
            if car_upended[id]%42==0 && chassis_hit(c,5000) chassis_explode(c);
        } else car_upended[id]=0;
        if c.damage>=80000 && c.damage<100000 {
            c.burn+=1;
            if c.burn==60 { c.burn=0; if chassis_hit(c,1000) chassis_explode(c); }
        }
    }
}
