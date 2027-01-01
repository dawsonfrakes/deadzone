// Fleet replication. A bit per row covers every car still at its parking
// spot. Touched cars within 750 m travel whole, own car first, then nearest.
NET_CARS :: 32;
FLEET_RANGE :: 750.0;
WRECK_KEEP :: 600; // ticks a wreck stays on the wire. Debris ends at 180.
Car_Batch :: struct {
    parked:[PARK_WORDS]u32;
    count:u32;
    cars:[NET_CARS]Vehicle_Frame;
}
// Kept apart from the live fleet, which prediction may have moved.
net_cars_authority:Car_Batch;

fleet_batch :: (b:*Car_Batch,x:float,z:float,own:int) {
    b.parked=net_parked; b.count=0;
    ranges:[NET_CARS]float=---; ids:[NET_CARS]u16=---; n:=0;
    for i:0..fleet_count-1 {
        id:=fleet_ids[i]; if fleet_parked(id) continue;
        v:=*net_vehicles[id];
        d:=car_square(v.x-x)+car_square(v.z-z);
        if id==cast(u16)own d= -1;
        else if d>FLEET_RANGE*FLEET_RANGE || v.wreck_ticks>=WRECK_KEEP continue;
        if n==NET_CARS && d>=ranges[n-1] continue;
        k:=n; if k==NET_CARS k-=1; else n+=1;
        while k>0 && ranges[k-1]>d { ranges[k]=ranges[k-1]; ids[k]=ids[k-1]; k-=1; }
        ranges[k]=d; ids[k]=id;
    }
    // In a fixed order, so that a car keeps its place between snapshots.
    for i:1..n-1 { id:=ids[i]; j:=i; while j>0 && ids[j-1]>id { ids[j]=ids[j-1]; j-=1; } ids[j]=id; }
    for i:0..n-1 b.cars[i]=net_vehicles[ids[i]];
    b.count=cast(u32)n;
}
// Everything below trusts nothing about the sender.
// Test the exponent first. Comparisons with NaN are not reliable here.
fleet_finite :: (v:float,limit:float)->bool { return ((cast(*u32)*v).*&0x7f800000)!=0x7f800000 && v>= -limit && v<=limit; }
fleet_valid :: (b:*Car_Batch)->bool {
    if b.count>NET_CARS return false;
    if PARK_ROWS%32 && b.parked[PARK_WORDS-1]>>(PARK_ROWS%32) return false;
    seated:Net_Set;
    for i:0..cast(int)b.count-1 {
        v:=*b.cars[i]; id:=cast(int)v.id;
        if id<1 || id>=VEHICLES || v.kind<1 || v.kind>4 || v.gear<1 || v.gear>4 || v.engine_off>2 || v.air>2 return false;
        if v.paint return false;
        row:=id-1-CAR_LOOSE;
        if row>=0 && (park_rows[row].kind!=v.kind || (b.parked[row>>5]>>cast(u32)(row&31))&1!=0) return false;
        for j:0..i-1 if b.cars[j].id==v.id return false;
        for v.occupants if it {
            if it>NET_SLOTS || it_index>=car_kinds[v.kind].seat_count || set_has(*seated,cast(int)it-1) return false;
            set_add(*seated,cast(int)it-1);
        }
        if v.bailed>NET_SLOTS || v.starter>NET_SLOTS || v.refueler>NET_SLOTS || v.damage>100000 ||
           v.hotwire>HOTWIRE_TICKS || v.refuel_ticks>REFUEL_TICKS return false;
        if !fleet_finite(v.x,20000) || !fleet_finite(v.y,20000) || !fleet_finite(v.z,20000) ||
           !fleet_finite(v.dx_error,1) || !fleet_finite(v.dz_error,1) || ((cast(*u64)*v.tank).*>>52)&2047==2047 || v.tank<0 || v.tank>10000 return false;
        for float.[v.angle,v.pitch,v.roll,v.speed,v.lateral,v.steer,v.spin,v.vy,v.shift,v.rpm,v.throttle,v.pedal,v.yaw_rate,v.pitch_rate,v.roll_rate]
            if !fleet_finite(it,1000) return false;
        for v.travel if !fleet_finite(it,1) return false;
    }
    return true;
}
fleet_apply :: (b:*Car_Batch) {
    for i:0..fleet_count-1 if !fleet_parked(fleet_ids[i]) net_vehicles[fleet_ids[i]].kind=0;
    for word:0..PARK_WORDS-1 {
        change:=net_parked[word]^b.parked[word];
        if !change continue;
        for bit:0..31 if (change>>cast(u32)bit)&1 {
            row:=word*32+bit;
            if (b.parked[word]>>cast(u32)bit)&1 net_vehicles[1+CAR_LOOSE+row]=park_pose(row);
            else net_vehicles[1+CAR_LOOSE+row].kind=0;
        }
        net_parked[word]=b.parked[word];
    }
    for i:0..cast(int)b.count-1 net_vehicles[b.cars[i].id]=b.cars[i];
    fleet_index(); vehicle_rides();
}
