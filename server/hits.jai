// Rounds and blades against the capsules of people.jai, and
// the rewind to the moment the shooter saw. Moments are kept at
// snapshot ticks and posed only when something comes near.
Hit_Moment :: struct {
    tick:u32; car:u16; solved:bool;
    act:Act; at:V3; turn:Quat; state:Body_State;
    joints:Hit_Joints;
}
HIT_MOMENTS :: 9; HIT_STEP :: 3;
Hit_History :: struct { session:u64; life:u32; count,head:u32; state:Body_State; past:[HIT_MOMENTS]Hit_Moment; now:Hit_Moment; now_tick:u32; }
hit_history:[NET_SLOTS]Hit_History;
Car_Moment :: struct { tick:u32; car:Vehicle_Frame; }
car_moments:[VEHICLES][HIT_MOMENTS]Car_Moment; car_moment_count:[VEHICLES]u8; // newest first from car_moment_head
car_moment_head:u32;
shot_seen:float64; shot_car:u16; // the same for the round in flight, read by chassis_contact

hit_moment :: (m:*Hit_Moment,id:u32,tick:u32) {
    peer:=*server_peers[id-1]; m.tick=tick; m.solved=false; m.act=act_of(*peer.fighter,id);
    c,seat:=vehicle_ride(id); m.car=0; if seat m.car=c.id;
    m.at,m.turn=body_place(*peer.player,*m.act,id);
    m.state=hit_history[id-1].state;
}
// Called when a snapshot leaves, so both sides know the same moments.
hits_keep :: () {
    if net_round.active && net_round.phase==ROUND_FORT { for *h:hit_history h.count=0; return; }
    for *peer:server_peers {
        h:=*hit_history[it_index];
        if !peer.session || peer.fighter.hp<=0 || h.session!=peer.session || h.life!=peer.fighter.life { h.count=0; h.session=peer.session; h.life=peer.fighter.life; }
        if !peer.session || peer.fighter.hp<=0 continue;
        act:=act_of(*peer.fighter,cast(u32)it_index+1); body_step(*h.state,*peer.player,*act,HIT_STEP/60.0);
        h.head=(h.head+HIT_MOMENTS-1)%HIT_MOMENTS; if h.count<HIT_MOMENTS h.count+=1;
        hit_moment(*h.past[h.head],cast(u32)it_index+1,server_clock);
    }
    car_moment_head=(car_moment_head+HIT_MOMENTS-1)%HIT_MOMENTS;
    for i:0..fleet_count-1 {
        id:=fleet_ids[i]; c:=*net_vehicles[id]; n:=*car_moment_count[id];
        if c.damage>=100000 { n.*=0; continue; }
        if n.* {
            last:=*car_moments[id][(car_moment_head+1)%HIT_MOMENTS]; dx:=last.car.x-c.x; dz:=last.car.z-c.z;
            if last.tick+HIT_STEP!=server_clock || last.car.kind!=c.kind || dx*dx+dz*dz>9 || walk_abs(last.car.y-c.y)>3 n.*=0;
        }
        if n.*<HIT_MOMENTS n.*+=1;
        m:=*car_moments[id][car_moment_head]; m.tick=server_clock; m.car=c.*;
    }
}
hit_past :: (h:*Hit_History,k:int)->*Hit_Moment { return *h.past[(cast(int)h.head+k)%HIT_MOMENTS]; }
hit_solve :: (id:u32,k:int) {
    h:=*hit_history[id-1]; m:=*h.now; if k>=0 m=hit_past(h,k);
    if m.solved return;
    hit_joints(*m.state,m.at,m.turn,*m.joints);
    m.solved=true;
}
hit_now :: (id:u32,fresh:bool) { // fresh: somebody may still move within this tick
    h:=*hit_history[id-1]; if !fresh && h.now_tick==server_clock return;
    h.now_tick=ifx fresh then cast(u32)0 else server_clock; hit_moment(*h.now,id,server_clock); hit_solve(id,-1);
}
// The kept moments around a tick, and how much of one tick of motion belongs
// to each interval. Nothing when the moment is too old or somebody jumped.
Hit_Bracket :: struct { a,b,c:int; w,u,v:float; ok:bool; }
hit_bracket :: (count:int,tick:float64,radius:float,x:float,z:float,look:$F,data:$D)->Hit_Bracket {
    near :: (mx:float,mz:float,x:float,z:float,radius:float)->bool { return (mx-x)*(mx-x)+(mz-z)*(mz-z)<radius*radius; }
    r:Hit_Bracket;
    for k:0..count-1 {
        t,mx,mz:=look(data,k); if cast(float64)t>tick continue;
        if tick-cast(float64)t>=HIT_STEP || !near(mx,mz,x,z,radius) return r;
        r.ok=true; r.a=k; r.b=k; r.c=k; if !k return r;
        nt,nx,nz:=look(data,k-1); if nt!=t+HIT_STEP || !near(nx,nz,x,z,radius) return r;
        r.b=k-1; r.c=k-1; spill:=cast(float)car_max(0,cast(float)(tick+1-cast(float64)nt));
        if spill>0 && k>1 { ft,fx,fz:=look(data,k-2); if ft==nt+HIT_STEP && near(fx,fz,x,z,radius) r.c=k-2; }
        r.w=cast(float)(tick-cast(float64)t)/HIT_STEP; r.u=(1-spill)/HIT_STEP; r.v=spill/HIT_STEP; return r;
    }
    return r;
}
// Where a car was at a drawn moment, and one tick later. False keeps it here.
car_then :: (id:u16,tick:float64)->bool,Vehicle_Frame,Vehicle_Frame {
    c:=*net_vehicles[id]; now:=c.*; look :: (id:u16,k:int)->u32,float,float { m:=*car_moments[id][(cast(int)car_moment_head+k)%HIT_MOMENTS]; return m.tick,m.car.x,m.car.z; }
    if !tick || c.damage>=100000 return false,now,now;
    r:=hit_bracket(cast(int)car_moment_count[id],tick,15,c.x,c.z,look,id); if !r.ok return false,now,now;
    a:=*car_moments[id][(cast(int)car_moment_head+r.a)%HIT_MOMENTS].car; b:=*car_moments[id][(cast(int)car_moment_head+r.b)%HIT_MOMENTS].car; d:=*car_moments[id][(cast(int)car_moment_head+r.c)%HIT_MOMENTS].car;
    turn :: (a:float,b:float)->float { t:=b-a; while t>cast(float)3.1415927 t-=cast(float)6.2831853; while t< -cast(float)3.1415927 t+=cast(float)6.2831853; return t; }
    was:=a.*; was.x+=(b.x-a.x)*r.w; was.y+=(b.y-a.y)*r.w; was.z+=(b.z-a.z)*r.w;
    was.angle+=turn(a.angle,b.angle)*r.w; was.pitch+=turn(a.pitch,b.pitch)*r.w; was.roll+=turn(a.roll,b.roll)*r.w;
    next:=was; next.x+=(b.x-a.x)*r.u+(d.x-b.x)*r.v; next.y+=(b.y-a.y)*r.u+(d.y-b.y)*r.v; next.z+=(b.z-a.z)*r.u+(d.z-b.z)*r.v;
    next.angle+=turn(a.angle,b.angle)*r.u+turn(b.angle,d.angle)*r.v; next.pitch+=turn(a.pitch,b.pitch)*r.u+turn(b.pitch,d.pitch)*r.v; next.roll+=turn(a.roll,b.roll)*r.u+turn(b.roll,d.roll)*r.v;
    return true,was,next;
}
// cruiser.passengerPose. The seat as its passenger saw it, for an unbroken
// ride with the same driver. Never a seat someone else held at that time.
car_ridden :: (id:u32,c:*Vehicle_Frame,seat:int,tick:float64)->Vehicle_Frame {
    now:=c.*; if !tick || seat<2 || c.occupants[seat-1]!=id return now;
    for k:0..cast(int)car_moment_count[c.id]-1 {
        m:=*car_moments[c.id][(cast(int)car_moment_head+k)%HIT_MOMENTS]; if m.car.occupants[0]!=c.occupants[0] return now;
        if m.car.occupants[seat-1]!=id {
            aboard:=false; for i:1..4 if m.car.occupants[i]==id aboard=true;
            if m.car.occupants[seat-1] || !aboard return now;
        }
        if cast(float64)m.tick<=tick { ok,was:=car_then(c.id,tick); if ok return was; return now; }
    }
    return now;
}
// combat.capsule. The shaft and both caps along a unit direction, or -1.
hit_sphere :: (oc:V3,d:V3,r:float)->float {
    b:=v_dot(oc,d); c:=v_dot(oc,oc)-r*r; if c<=0 return 0;
    h:=b*b-c; if b<0 && h>=0 return -b-cast(float)sqrt_fn(h);
    return -1;
}
hit_capsule :: (o:V3,d:V3,a:V3,b:V3,r:float)->float {
    axis:=v_add(b,a,-1); oc:=v_add(o,a,-1); len2:=v_dot(axis,axis); if len2<0.000000001 return hit_sphere(oc,d,r);
    u:=v_dot(axis,d); v:=v_dot(axis,oc); A:=len2-u*u; B:=len2*v_dot(oc,d)-v*u; C:=len2*(v_dot(oc,oc)-r*r)-v*v;
    if C<=0 && v>=0 && v<=len2 return 0;
    h:=B*B-A*C;
    if h>=0 && A>0.000000001 { t:=(-B-cast(float)sqrt_fn(h))/A; s:=v+t*u; if t>=0 && s>=0 && s<=len2 return t; }
    x:=hit_sphere(oc,d,r); y:=hit_sphere(v_add(o,b,-1),d,r);
    if x<0 return y; if y<0 return x; return car_min(x,y);
}
// The limb's middle moves with the round's frame. Its turning is bounded and
// split only where a contact is possible. Fractions of the tick, or -1.
hit_interval :: (o:V3,d:V3,len:float,a:V3,b:V3,r:float,turn:V3,speed:float,lo:float,hi:float)->float {
    mid:=(lo+hi)*0.5; margin:=speed*(hi-lo)*0.5; split:=margin>0.0005; reach:=r; if split reach+=margin;
    t:=hit_capsule(v_add(o,d,len*lo),d,v_add(a,turn,mid),v_add(b,turn,-mid),reach);
    if t<0 || t>len*(hi-lo) return -1;
    if !split return lo+t/len;
    f:=hit_interval(o,d,len,a,b,r,turn,speed,lo,mid); if f>=0 return f;
    return hit_interval(o,d,len,a,b,r,turn,speed,mid,hi);
}
// The nearest part of one body along a segment. steps is its motion meanwhile.
hit_body :: (j:*Hit_Joints,steps:*Hit_Joints,from:V3,dir:V3,length:float,padding:float,limit:float)->float,int {
    best:=limit; region:= -1;
    for part:HIT_PARTS {
        a:=j.*[part.a]; b:=j.*[part.b]; da,db:V3; t:float; if steps { da=steps.*[part.a]; db=steps.*[part.b]; }
        if it_index==1 { tip:=hit_chest(a,b); if steps db=v_add(hit_chest(v_add(a,da),v_add(b,db)),tip,-1); b=tip; }
        if steps {
            ray:=v_add(.[dir[0]*length,dir[1]*length,dir[2]*length],v_add(da,db),-0.5); len:=v_len(ray); d:=dir; if len>0 d=.[ray[0]/len,ray[1]/len,ray[2]/len];
            half:=v_add(da,db,-1); half=.[half[0]*0.5,half[1]*0.5,half[2]*0.5];
            t=hit_interval(from,d,car_max(len,0.000000001),a,b,part.radius+padding,half,v_len(half),0,1); if t>=0 t*=length;
        } else t=hit_capsule(from,dir,a,b,part.radius+padding);
        if t>=0 && t<best { best=t; region=part.region; }
    }
    return best,region;
}
// Point and report: an entry in this log and nothing else. It cannot change
// anybody's session. Once in five seconds, in a live round.
report_after:[NET_SLOTS]u32;
server_report_player :: (id:u32) {
    p:=*server_peers[id-1]; f:=*p.fighter;
    if !net_round.active || net_round.phase!=ROUND_LIVE || net_round_players[id-1].phase!=ROUND_LIVE || f.hp<=0 || server_clock<report_after[id-1] return;
    report_after[id-1]=server_clock+300;
    ray:=sight_ray(f,*p.player); cp:=car_cos(ray.pitch); dir:V3=.[-car_sin(ray.yaw)*cp,car_sin(ray.pitch),-car_cos(ray.yaw)*cp];
    who,skip9,far:=hit_nearest(id,ray.cam,dir,185,185,0.04,0,0,false,true);
    if !who || !strike_clear(ray.cam,v_add(ray.cam,dir,far)) { inventory_note(f,.NO_REPORT); return; }
    print("% reports % in tick % of the match with the seed %\n",text_of(net_names[id-1]),text_of(net_names[who-1]),server_clock,net_round.seed);
    inventory_note(f,.REPORTED,0,who);
}
// Everybody but one along a segment, as they were at a moment or, with 0, as
// they are. The id of the first, the region and the distance to it.
hit_nearest :: (owner:u32,from:V3,dir:V3,length:float,limit:float,padding:float,tick:float64,own_car:u16,moving:bool,fresh:bool)->u32,int,float {
    victim:u32; region:int; best:=limit;
    for *peer:server_peers {
        id:=cast(u32)it_index+1; if !peer.session || peer.fighter.hp<=0 || id==owner continue;
        p:=*peer.player; c,seat:=vehicle_ride(id); x:=p.x; z:=p.z; if seat { x=c.x; z=c.z; }
        // 3 m of history on foot or 15 m in a car or under a canopy, and 5 m for the reach of a pose.
        fast:=seat!=0 || (net_round.active && net_round_players[it_index].chute!=0);
        dx:=dir[0]*length; dz:=dir[2]*length; u:=x-from[0]; v:=z-from[2]; f:=car_range((u*dx+v*dz)/car_max(0.000001,dx*dx+dz*dz),0,1);
        near:float=8; if fast near=20; u-=f*dx; v-=f*dz; if u*u+v*v>near*near continue;
        h:=*hit_history[it_index]; joints,steps:Hit_Joints; rewound:=false;
        if tick && h.count && h.session==peer.session && h.life==peer.fighter.life && !(seat && c.id==own_car) {
            look :: (h:*Hit_History,k:int)->u32,float,float { m:=hit_past(h,k); return m.tick,m.at[0],m.at[2]; }
            r:=hit_bracket(cast(int)h.count,tick,ifx fast then cast(float)15 else cast(float)3,x,z,look,h);
            car:u16; if seat car=c.id;
            if r.ok {
                a:=hit_past(h,r.a); b:=hit_past(h,r.b); d:=hit_past(h,r.c);
                if a.car==car && a.act.seat==cast(u32)seat {
                    rewound=true; hit_solve(id,r.a); hit_solve(id,r.b); hit_solve(id,r.c);
                    for *j:joints { i:=it_index; step:=v_add(b.joints[i],a.joints[i],-1); j.*=v_add(a.joints[i],step,r.w); steps[i]=v_add(.[step[0]*r.u,step[1]*r.u,step[2]*r.u],v_add(d.joints[i],b.joints[i],-1),r.v); }
                }
            }
        }
        if !rewound { hit_now(id,fresh); joints=h.now.joints; }
        t,part:=hit_body(*joints,ifx rewound && moving then *steps else null,from,dir,length,padding,best);
        if part>=0 { best=t; region=part; victim=id; }
    }
    return victim,region,best;
}
