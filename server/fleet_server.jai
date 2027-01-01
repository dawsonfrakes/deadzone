// Fleet duties of the authority: spawns, driverless motion and passenger
// aim. Cars at rest cost one test per tick, parked ones a bit test.
server_coast_patches:[4]Walk_Patch;
server_coast_used:[4]u32;

fleet_open :: () {
    fleet_clear();
    car_authority=true;
    for i:1..VEHICLES-1 { cargo_select(i); cargo_reset(); }
    net_patch=*server_coast_patches[0];
    if net_match.elimination fleet_plan(chance());
    vehicle_rides(); vehicle_select(0);
}
// Four jeeps and four ATVs around the airfield while a match gathers. The
// places are looked for once. A wreck comes back after ten seconds.
fort_places:[CAR_LOOSE]Vehicle_Frame; fort_found:int; fort_looked:bool;
fort_car_put :: (i:int) {
    id:=fort_places[i].id; net_vehicles[id]=fort_places[i]; car_from[id]=.{}; car_drivers[id]=.{}; car_contacts[id]=.{}; car_upended[id]=0;
    kept:=net_cargo; cargo_select(cast(int)id); net_cargo.*=.{}; net_cargo.parts=15; net_cargo=kept;
}
fort_cars_open :: () {
    if !net_round.active || training_on return;
    if !fort_looked {
        fort_looked=true; seed:=7129; net_patch=*server_coast_patches[0];
        for 1..400 if fort_found<CAR_LOOSE {
            x:=cast(float)(FORT_X-90+180*round_roll(*seed)); z:=cast(float)(FORT_Z-30+130*round_roll(*seed)); a:=cast(float)(ROUND_TAU*round_roll(*seed));
            v:=*fort_places[fort_found]; v.*=.{}; v.id=cast(u16)(fort_found+1); v.kind=ifx fort_found%2 then cast(u8)CAR_ATV else CAR_JEEP; v.gear=1; v.tank=7500;
            level:=walk_ground(x,z,0); walk_visit(net_patch,x,z,level); y:=walk_height(x,z,level+1,WALK_NONE); if y==WALK_NONE || y>level+0.5 || yard_holds(x,z) continue;
            if !vehicle_place(v,x,z,cast(float)y,a) || walk_abs(v.y-cast(float)y)>0.6 || walk_abs(v.pitch)>0.15 || walk_abs(v.roll)>0.15 continue;
            c:Car; car_load(*c,v,v.id); if !car_room(*c,c.x,c.z) continue;
            near:=false; for i:0..fort_found-1 { dx:=fort_places[i].x-x; dz:=fort_places[i].z-z; if dx*dx+dz*dz<64 near=true; } if near continue;
            fort_found+=1;
        }
        if fort_found<CAR_LOOSE puts("Fewer cars on the airfield");
    }
    for i:0..fort_found-1 fort_car_put(i);
    fleet_index(); vehicle_rides();
}
fort_cars_step :: () {
    for i:0..fort_found-1 { v:=*net_vehicles[fort_places[i].id]; if v.kind && v.damage>=100000 && v.wreck_ticks>=WRECK_KEEP { fort_car_put(i); fleet_index(); vehicle_rides(); } }
}
fort_cars_close :: () {
    if training_on return;
    for *peer:server_peers if peer.session fleet_leave(cast(u32)it_index+1);
    for i:0..fort_found-1 net_vehicles[fort_places[i].id]=.{};
    fleet_index(); vehicle_rides(); vehicle_select(0);
}
fleet_leave :: (id:u32) {
    c:=vehicle_ride(id);
    if c vehicle_release(id,c);
    for i:0..fleet_count-1 if cast(u32)net_vehicles[fleet_ids[i]].bailed==id net_vehicles[fleet_ids[i]].bailed=0;
}
// Any player's collision window that covers the car, or one of the spares.
fleet_patch :: (c:*Vehicle_Frame)->*Walk_Patch {
    for *peer:server_peers if peer.session && walk_covers(server_patch(it_index),c.x,c.z,c.y) return server_patch(it_index);
    oldest:=0;
    for *w:server_coast_patches {
        if walk_covers(w,c.x,c.z,c.y) { server_coast_used[it_index]=server_clock; return w; }
        if server_coast_used[it_index]<server_coast_used[oldest] oldest=it_index;
    }
    server_coast_used[oldest]=server_clock;
    return *server_coast_patches[oldest];
}
fleet_step :: () {
    for i:0..fleet_count-1 {
        c:=*net_vehicles[fleet_ids[i]];
        if c.occupants[0] || c.damage>=100000 || fleet_parked(c.id) || !vehicle_moving(c) continue;
        net_patch=fleet_patch(c);
        vehicle_coast(c);
    }
    // Driver order is arbitrary. Refresh every rider once the final poses
    // are known, including coasting and rejected moves.
    for *peer:server_peers {
        c,seat:=vehicle_ride(cast(u32)it_index+1);
        if c && peer.session vehicle_locate(*peer.player,c,seat);
    }
}
// A passenger fires from inside the window band. The elevated chase camera
// only selects a point of aim, never a clear path past cover.
vehicle_aim :: (id:u32,ray:*Shot_Ray,p:*Walker) {
    c,seat:=vehicle_ride(id);
    if !c return;
    seen:=car_ridden(id,c,seat,command_seen); origin:=vehicle_eye(*seen,seat);
    if !p.first_person {
        sy:=car_sin(ray.yaw); cy:=car_cos(ray.yaw); sp:=car_sin(ray.pitch); cp:=car_cos(ray.pitch);
        start:V3=.[origin[0],seen.y+1.83,origin[2]]; reach:V3=.[-185*sy*cp,185*sp,-185*cy*cp];
        t:=frag_trace(start,reach);
        d:=frag_unit(prop_sub(prop_add(start,reach,t),origin));
        ray.yaw=cast(float)atan2_fn(-d[0],-d[2]); ray.pitch=cast(float)d_asin(d[1]);
    }
    ray.hand=origin; ray.cam=origin;
}
