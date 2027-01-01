// One slot per pellet. At 60 Hz even continuous shotgun fire from all
// sixteen peers fits in this pool for a four-second projectile lifetime.
Flying_Round :: struct {
    owner,weapon,ticks,shot:u32; // weapon is a gun number
    arrow,row:u32; // row counts launches, for net_rounds
    crossed:[64]u32;
    n_crossed:int;
    session:u64;
    seen:float64; car:u16; // hits.jai: the moment the shooter saw, and the car they fired from
    x,y,z,vx,vy,vz,distance:float;
    hand,cam:V3; // the first tick clears both sight lines
}
flying:[2048]Flying_Round;
flying_count:int;
shot_serial:u32;
scatter_value :: (seed:*int)->float {
    seed.*=seed.* * 16807%2147483647;
    return cast(float)seed.* / cast(float)2147483647;
}
shoot :: (id:u32,ray:*Shot_Ray,f:*Fighter,session:u64,tick:u32,seen:float64=0,car:u16=0) {
    n:=gun_number(f.slot); speed:=gun_specs[n-1].speed0;
    count:=1;
    if n==GUN_SG count=12;
    if flying_count+count>flying.count return;
    shot_serial+=1;
    sy:=cast(float)sin_fn(ray.yaw); cy:=cast(float)cos_fn(ray.yaw);
    sp:=cast(float)sin_fn(ray.pitch); cp:=cast(float)cos_fn(ray.pitch);
    seed:=cast(int)ray.seed;
    // Launch level with the hands so an over-the-shoulder round starts at the
    // body and not at the camera behind it.
    ahead:=(ray.hand[0]-ray.cam[0])*-sy*cp+(ray.hand[1]-ray.cam[1])*sp+(ray.hand[2]-ray.cam[2])*-cy*cp-0.08;
    if ahead<0 ahead=0;
    phase:=scatter_value(*seed)*6.2831853;
    angle:=2.35-ray.zoom;
    angle*=0.01745329;
    cone:=cast(float)(sin_fn(angle)/cos_fn(angle));
    for i:0..count-1 {
        r:=*flying[flying_count]; flying_count+=1;
        r.*=.{}; r.shot=shot_serial; r.seen=seen; r.car=car; r.owner=id; r.session=session; r.weapon=n;
        if gun_bow(n) r.arrow=f.arrow;
        r.hand=ray.hand; r.cam=ray.cam;
        r.x=ray.cam[0]-sy*cp*ahead; r.y=ray.cam[1]+sp*ahead; r.z=ray.cam[2]-cy*cp*ahead;
        dx:=-sy*cp; dy:=sp; dz:=-cy*cp;
        if count>1 {
            theta:=phase+2.3999632*cast(float)i+0.35*(scatter_value(*seed)-0.5);
            radius:=cone*cast(float)sqrt_fn((cast(float)i+scatter_value(*seed))/12);
            right:=radius*cast(float)cos_fn(theta); up:=radius*cast(float)sin_fn(theta);
            dx+=cy*right+sy*sp*up; dy+=cp*up; dz+= -sy*right+cy*sp*up;
        }
        scale:=speed/cast(float)sqrt_fn(dx*dx+dy*dy+dz*dz);
        r.vx=dx*scale; r.vy=dy*scale; r.vz=dz*scale;
        r.row=net_round_rows; net_round_rows+=1;
        net_rounds[r.row%net_rounds.count]=.{r.x,r.y,r.z,r.vx,r.vy,r.vz,tick,ROUND_FLYING,cast(u8)n,cast(u8)r.arrow};
    }
}
advance_round :: (r:*Flying_Round)->float,float,float {
    v:V3=.[r.vx,r.vy,r.vz]; d:=flight_step(r.weapon,*v);
    r.vx=v[0]; r.vy=v[1]; r.vz=v[2]; r.ticks+=1;
    return d[0],d[1],d[2];
}
