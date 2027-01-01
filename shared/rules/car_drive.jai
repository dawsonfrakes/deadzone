// game/vehicle.lua drive, advance, release and tumble for every chassis.
// The replicated frame is single precision. x and z carry their residue, so
// sub-ULP travel survives this far from the middle. Server, prediction and replay
// run the same step from the same frame.
Car :: struct {
    id,kind:int;
    k:*Car_Kind;
    driver:bool;
    x,y,z,angle,pitch,roll,speed,lateral,steer,spin,vy:float64;
    shift,rpm,throttle,pedal,yaw_rate,pitch_rate,roll_rate:float64;
    travel:[4]float64;      // left rear, left front, right rear, right front
    gear,engine_off,air:int;
    brake,skid,boosting:bool;
    crash:float64;          // hardest lost normal speed, for the authority
    breaking:bool;          // fences may give way on this tick
}
Car_Command :: struct { a,b:float64; hand,sprint:bool; dive:bool; } // dive is for wings.jai
car_load :: (c:*Car,f:*Vehicle_Frame,id:int) {
    c.id=id; c.kind=f.kind; c.k=*car_kinds[f.kind]; c.driver=f.occupants[0]!=0;
    c.x=cast(float64)f.x+f.dx_error; c.y=f.y; c.z=cast(float64)f.z+f.dz_error;
    c.angle=f.angle; c.pitch=f.pitch; c.roll=f.roll; c.speed=f.speed; c.lateral=f.lateral;
    c.steer=f.steer; c.spin=f.spin; c.vy=f.vy; c.shift=f.shift; c.rpm=f.rpm;
    c.throttle=f.throttle; c.pedal=f.pedal; c.yaw_rate=f.yaw_rate; c.pitch_rate=f.pitch_rate; c.roll_rate=f.roll_rate;
    for i:0..3 c.travel[i]=f.travel[i];
    c.gear=f.gear; c.engine_off=f.engine_off; c.air=f.air; c.brake=f.brake; c.skid=f.skid; c.boosting=f.boost;
}
car_store :: (c:*Car,f:*Vehicle_Frame) {
    // Whole turns carry no meaning and would cost precision.
    if c.angle>D_PI c.angle-=2*D_PI; if c.angle< -D_PI c.angle+=2*D_PI;
    f.x=cast(float)c.x; f.dx_error=cast(float)(c.x-f.x); f.y=cast(float)c.y;
    f.z=cast(float)c.z; f.dz_error=cast(float)(c.z-f.z);
    f.angle=cast(float)c.angle; f.pitch=cast(float)c.pitch; f.roll=cast(float)c.roll;
    f.speed=cast(float)c.speed; f.lateral=cast(float)c.lateral; f.steer=cast(float)c.steer; f.spin=cast(float)c.spin;
    f.vy=cast(float)c.vy; f.shift=cast(float)c.shift; f.rpm=cast(float)c.rpm; f.throttle=cast(float)c.throttle;
    f.pedal=cast(float)c.pedal; f.yaw_rate=cast(float)c.yaw_rate; f.pitch_rate=cast(float)c.pitch_rate; f.roll_rate=cast(float)c.roll_rate;
    for i:0..3 f.travel[i]=cast(float)c.travel[i];
    f.gear=cast(u8)c.gear; f.air=cast(u8)c.air; f.brake=c.brake; f.skid=c.skid; f.boost=c.boosting;
}
// Signed forward speed. Path speed includes lateral slip.
car_ahead :: (c:*Car)->float64 {
    v:=d_sqrt(d_max(0,c.speed*c.speed-c.lateral*c.lateral));
    if c.speed<0 return -v; return v;
}
car_out :: (a:float64,u:float64,v:float64)->float64,float64 { return u*d_cos(a)+v*d_sin(a),v*d_cos(a)-u*d_sin(a); }
car_into :: (a:float64,x:float64,z:float64)->float64,float64 { return x*d_cos(a)-z*d_sin(a),x*d_sin(a)+z*d_cos(a); }

car_floor :: (c:*Car,x:float64,z:float64,a:float64,u:float64,v:float64)->float64 {
    dx,dz:=car_out(a,u,v);
    level:=c.y+v*d_tan(c.pitch)+u*d_tan(c.roll)+0.09;
    h:=car_height(x+dx,z+dz,level);
    if h!=WALK_NONE return h;
    // The suspension can trail a sharp rise. A wheel under open ground must
    // climb back onto it.
    h=car_terrain(x+dx,z+dz);
    if h<level+2.5 && h>level-18 return h;
    return WALK_NONE;
}
// Floors under left rear, left front, right rear and right front.
car_floors :: (c:*Car,x:float64,z:float64,a:float64)->[4]float64,bool {
    f:[4]float64; ok:=true;
    for i:0..3 {
        u:=c.k.half; if i>1 u= -u; v:=c.k.rear; if i&1 v=c.k.front;
        f[i]=car_floor(c,x,z,a,u,v); if f[i]==WALK_NONE ok=false;
    }
    return f,ok;
}
Car_Move :: struct { moved,normal,solid,banked,launched:bool; nx,nz,high,grade,bank:float64; }
// How a car rides, from January 2017 footage (docs/VEHICLES.md, "Ride on hills").
// Over rolling grass and down hills the wheels stay on the ground. Off a lip or a
// crest the car flies free with the speed it had, comes down once and settles.
// jump tells the two apart: where the ground falls away faster than gravity, the
// flight ahead is worked out, and only one that gets this many meters clear is flown.
// On anything less the wheels are held down, pulled by up to pull. damp is the body's
// damping against critical, wheel that of the wheels at a landing. gap is how far an
// axle may hang before the rigid body takes over.
// Without jump the ride is the one fitted to the old recordings, JANUARY_RIDE.
// With steer the front wheels turn in the air too, and pull the nose around a
// little each time they touch down. January's did not. With roads no car gets below a big road.
Car_Ride :: struct { gap,float_at,pull,kick:float64; steer,roads:bool; jump,damp,wheel:float64; }
JANUARY_RIDE :: Car_Ride.{0.12,0.08,16,1,false,false,0,0,0};
car_ride:=Car_Ride.{0.40,1000,45,0.2,true,true,0.20,0.8,0.7};
// Would the car, let go now, get clear of the ground ahead by car_ride.jump? The
// patch around a car always reaches 10 m, so everyone sees the same ground there,
// and the terrain beyond is the same for all.
car_flies :: (c:*Car,vx:float64,vz:float64)->bool {
    over:float64;
    for i:1..24 {
        t:=0.05*cast(float64)i; dx:=vx*t; dz:=vz*t; y:=c.y+c.vy*t-8*t*t; h:float64;
        if car_flat return false;
        if !walk_world || (d_abs(dx)<9 && d_abs(dz)<9) {
            h=car_height(c.x+dx,c.z+dz,y+0.4); if h==WALK_NONE return y-c.y< -car_ride.jump;
            over=d_range(h-round_terrain(c.x+dx,c.z+dz),0,1); // a road lies on the terrain
        } else h=round_terrain(c.x+dx,c.z+dz)+over;
        if y-h>car_ride.jump return true;
        if i>2 && y<h return false;
    }
    return false;
}
// settle keeps the springs working on a chassis that has nowhere to go.
car_advance :: (c:*Car,rate:float64,accel:float64,vx:float64,vz:float64,settle:bool=false)->Car_Move {
    r:Car_Move; dt:float64=1.0/60;
    a:=c.angle+rate*dt; x:=c.x+vx*dt; z:=c.z+vz*dt;
    if !car_in_bounds(x,z) return r;
    f,ok:=car_floors(c,x,z,a);
    lr:=f[0]; lf:=f[1]; rr:=f[2]; rf:=f[3]; l:=c.k.half;
    if !settle for i:0..3 {
        u:=l; if i>1 u= -u; v:=c.k.rear; if i&1 v=c.k.front; dx,dz:=car_out(a,u,v); y:=c.y+v*d_tan(c.pitch)+u*d_tan(c.roll);
        if road_over(x+dx,y,z+dz)==WALK_NONE continue;
        px,pz:=car_out(c.angle,u,v); if road_over(c.x+px,y,c.z+pz)!=WALK_NONE continue; // on its way out
        r.solid=true; r.high=0.41; r.normal,r.nx,r.nz=road_out(x+dx,y,z+dz); return r;
    }
    // An axle or a whole side over a drop leaves the four-wheel plane. The
    // rigid body takes over with every wheel falling onto its own floor.
    tp:=d_tan(c.pitch); tr:=d_tan(c.roll); gap:[4]float64;
    for i:0..3 {
        u:=l; if i>1 u= -u; v:=c.k.rear; if i&1 v=c.k.front;
        gap[i]=9; if f[i]!=WALK_NONE gap[i]=d_min(9,c.y+v*tp+u*tr-f[i]);
    }
    most:=d_max(d_max(d_min(gap[1],gap[3]),d_min(gap[0],gap[2])),d_max(d_min(gap[1],gap[0]),d_min(gap[3],gap[2])));
    least:=d_min(d_min(gap[0],gap[1]),d_min(gap[2],gap[3]));
    // Springs reach a few centimetres past rest. Beyond that January's cars
    // fly on the attitude and speed they left the ground with.
    fast:=d_abs(c.speed)>3;
    limit:float64=1.3; if fast limit=car_ride.gap*0.8;
    if (most>car_ride.gap && (fast || (most>0.4 && most-least>0.35))) || least>limit { r.launched=true; return r; }
    if !ok return r;
    front:=(lf+rf)*0.5; rear:=(lr+rr)*0.5;
    grade:=(front-rear)/(c.k.front-c.k.rear); bank:=(lf+lr-rf-rr)/(4*l);
    if d_abs(grade)>d_max(0.75,d_abs(tp)) || d_abs(bank)>d_max(0.65,d_abs(tr)) {
        r.banked=true; r.grade=grade; r.bank=bank; return r;
    }
    ground:=rear-c.k.rear*grade;
    if ground>c.y+0.39 && !settle return r;
    lift:=ground-c.y; smooth:=car_ride.jump>0;
    rise:=(vx*d_sin(a)+vz*d_cos(a))*grade+(vx*d_cos(a)-vz*d_sin(a))*bank;
    omega:=c.k.spring*1.3; damp:float64=11; if smooth damp=2*omega*car_ride.damp;
    want:=omega*omega*lift-damp*(c.vy-rise);
    if smooth && fast && !settle && want< -16 && car_flies(c,vx,vz) { r.launched=true; return r; }
    if !settle {
        hit,nx,nz:=fleet_overlaps(c.id,c.kind,x,ground,z,a); high:float64; edge:=hit;
        if !hit hit,edge,nx,nz,high=car_hull_blocked(c,x,d_max(c.y,ground),z,a,grade,bank,c.breaking);
        if hit { r.solid=true; r.normal=edge; r.nx=nx; r.nz=nz; r.high=high; return r; }
    }
    if c.breaking car_strike(c,x,ground,z,a,vx,vz);
    c.x=x; c.z=z; c.angle=a;
    if lift< -car_ride.float_at {
        c.vy-=16*dt; c.pitch_rate*=0.97; c.roll_rate*=0.97; c.air=1;
    } else {
        impact:float64; if c.air==1 impact=d_max(0,rise-c.vy);
        c.air=0;
        slow:=40*d_sat(4-d_abs(c.speed));
        c.vy+=d_max(-car_ride.pull-slow,want)*dt; push:=d_max(-16-slow,want)*dt; // the added hold does not brake the car
        if d_abs(push)>0.02 && c.speed!=0 {
            forward:=car_ahead(c); loss:=push*grade; if forward<0 loss= -loss;
            if loss>0.05 loss*=1.7;
            kept:=d_range(1-loss/d_max(4,d_abs(forward)),0.9,1.1);
            c.speed*=kept; c.lateral*=kept;
        }
        pitch:=d_atan(grade)+d_range(accel*0.0005,-0.012,0.012);
        roll:=d_atan(bank)+d_range(rate*c.speed*0.002,-0.065,0.065);
        // +X is left. A left turn compresses the outside spring.
        lean:float64=20; heel:float64=21; if smooth { hill:=d_sat((d_abs(grade)+d_abs(bank))*12); most:=2*c.k.spring*car_ride.damp; lean+=(most-lean)*hill; heel+=(most-heel)*hill; } // a level road keeps its measured lean
        c.pitch_rate+= -impact*0.22+((pitch-c.pitch)*c.k.spring*c.k.spring-lean*c.pitch_rate)*dt;
        c.roll_rate+=((roll-c.roll)*c.k.spring*c.k.spring-heel*c.roll_rate)*dt;
    }
    c.y+=c.vy*dt;
    if c.y<ground-0.09 {
        // Climb out of deep ground at a steady pace instead of popping up.
        step:float64=9.0; top:float64=99.0; if settle { step=6*dt; top=1; }
        // Going down a hill the ground falls too. Stopping the body there threw it up again.
        least:float64; if smooth && !settle least=rise;
        c.y=d_min(ground-0.09,c.y+step); c.vy=d_max(least,d_min(top,c.vy));
    }
    c.pitch=d_range(c.pitch+c.pitch_rate*dt,-0.76,0.76);
    c.roll=d_range(c.roll+c.roll_rate*dt,-0.72,0.72);
    for i:0..3 {
        u:=l; if i>1 u= -u; v:=c.k.rear; if i&1 v=c.k.front;
        c.travel[i]=d_range(f[i]-c.y-v*d_sin(c.pitch)-u*d_sin(c.roll),-0.15,0.15);
    }
    car_wheel(c,c.speed);
    r.moved=true; return r;
}
car_wheel :: (c:*Car,speed:float64) {
    c.spin+=speed/(60*c.k.radius);
    while c.spin>=2*D_PI c.spin-=2*D_PI;
    while c.spin<0 c.spin+=2*D_PI;
}

// Standing pose at one spot, without the motion limits above.
car_stand :: (c:*Car,x:float64,z:float64,a:float64)->bool,float64,float64,float64 {
    f,ok:=car_floors(c,x,z,a);
    if !ok return false,0,0,0;
    grade:=(f[1]+f[3]-f[0]-f[2])/(2*(c.k.front-c.k.rear)); bank:=(f[1]+f[0]-f[3]-f[2])/(4*c.k.half);
    if d_abs(grade)>0.75 || d_abs(bank)>0.65 return false,0,0,0;
    return true,(f[0]+f[2])/2-c.k.rear*grade,grade,bank;
}
car_wedged :: (c:*Car,x:float64,z:float64)->bool,float64 {
    ok,ground,grade,bank:=car_stand(c,x,z,c.angle);
    if !ok return true,0;
    if fleet_overlaps(c.id,c.kind,x,ground,z,c.angle) return true,ground;
    return car_hull_blocked(c,x,ground,z,c.angle,grade,bank,false),ground;
}
// Turning beside a trunk or landing on a rock can leave the hull inside it,
// where every direction is refused. Ease toward the nearest way out.
car_open :: (c:*Car,x:float64,z:float64)->bool,float64 {
    blocked,ground:=car_wedged(c,x,z);
    if blocked return false,0;
    for way:float64.[1,-1] {
        clear:=true;
        for i:1..5 {
            u,v:=car_out(c.angle,0,way*cast(float64)i*0.12);
            if car_wedged(c,x+u,z+v) { clear=false; break; }
        }
        if clear return true,ground;
    }
    return false,0;
}
// Room to drive off, ahead or behind.
car_room :: (c:*Car,x:float64,z:float64)->bool {
    for way:float64.[1,-1] { clear:=true; for i:1..4 { u,v:=car_out(c.angle,0,way*cast(float64)i*0.6); if car_wedged(c,x+u,z+v) { clear=false; break; } } if clear return true; }
    return false;
}
car_free :: (c:*Car)->bool {
    dt:float64=1.0/60;
    here,ground:=car_open(c,c.x,c.z);
    if here { if ground>c.y+0.39 c.y=d_min(ground,c.y+2.4*dt); return false; }
    for d:float64.[0.1,0.25,0.5,0.9,1.4,2,3,4.2,5.5] for i:0..7 {
        u,v:=car_out(c.angle+cast(float64)i*D_PI/4,0,d);
        ok,level:=car_open(c,c.x+u,c.z+v);
        if !ok || level>=c.y+1.2 || !car_way(c,u,v,level,d) continue;
        f:=d_min(1,2.4*dt/d);
        c.x+=u*f; c.z+=v*f; c.y+=(level-c.y)*f;
        return true;
    }
    return false;
}
// A longer way out may not lead through a wall or down a cliff.
car_way :: (c:*Car,u:float64,v:float64,level:float64,d:float64)->bool {
    if d<=2 return true; if d_abs(level-c.y)>1.5 return false;
    return !walk_world || walk_line(.[c.x,c.y+1.1,c.z],.[c.x+u,level+1.1,c.z+v]);
}
// A push that a wall or a trunk keeps from ending puts the car on its wheels at
// the nearest clear place.
car_upright :: (c:*Car)->bool {
    up:=d_cos(c.pitch)*d_cos(c.roll); q:=c.*; q.pitch=0; q.roll=0;
    floor:=roll_floor(c.x,c.y+up*c.k.mass_y,c.z,0.6); if floor==WALK_NONE return false; q.y=floor;
    // First as it stands, then turned, and at last wherever it fits.
    for pass:0..5 for d:float64.[0,0.25,0.5,0.9,1.4,2,3,4.2,5.5] for i:0..7 {
        turns:=float64.[0,0.6,-0.6,1.2,-1.2,0]; q.angle=c.angle+turns[pass];
        u,v:=car_out(c.angle+cast(float64)i*D_PI/4,0,d); if !d && i break;
        ok:=car_open(*q,c.x+u,c.z+v); if !ok || (pass<5 && !car_room(*q,c.x+u,c.z+v)) continue;
        stands,level,grade,bank:=car_stand(*q,c.x+u,c.z+v,q.angle); if !stands || d_abs(level-floor)>1.5 || !car_way(*q,u,v,level,d) continue;
        c.x+=u; c.z+=v; c.y=level; c.angle=q.angle; c.pitch=d_atan(grade); c.roll=d_atan(bank);
        c.speed=0; c.lateral=0; c.vy=0; c.pitch_rate=0; c.yaw_rate=0; c.roll_rate=0; c.air=0; c.shift=0; c.travel=.[0,0,0,0];
        return true;
    }
    return false;
}
// Off the wheels. air=2 hands the chassis to rollover.jai until three wheels
// carry it again. shift counts seconds at rest, -1 marks a sleeping body and
// -10 upward times a flip, and -7 upward the landing after it.
car_topple :: (c:*Car,vx:float64,vz:float64,rate:float64) {
    c.air=2; c.shift=0;
    c.roll_rate=d_range(c.roll_rate+rate,-9,9); c.pitch_rate=d_range(c.pitch_rate,-4,4);
    c.skid=false; c.boosting=false; c.throttle=0;
    side,ahead:=car_into(c.angle,vx,vz);
    c.speed=d_sqrt(vx*vx+vz*vz); if ahead<0 c.speed= -c.speed;
    c.lateral=side;
}
CAR_FLIP :: 1.2; // flipvehicle_duration_apply
AIR_LOCK :: 0.14; // the wheels turn at least this far in the air, however fast
car_flipping :: (c:*Car) {
    dt:float64=1.0/60; c.shift+=dt;
    left:= -10+CAR_FLIP-c.shift;
    lean:=atan2_fn(d_sin(c.roll),d_cos(c.roll));
    if c.shift> -7.5 { // upright, coming down on its wheels
        if c.shift> -6 { if !car_upright(c) c.shift=0; }
        return;
    }
    if d_cos(c.pitch)*d_cos(c.roll)>0.8 { c.shift= -7; return; }
    if left<= -0.6 { if !car_upright(c) c.shift=0; return; }
    way:float64=1;
    if d_abs(lean)>2.4 { if c.roll_rate<0 way= -1; } else if lean>0 way= -1;
    angle:=d_abs(lean); if way*lean>0 angle=2*D_PI-angle;
    c.roll_rate=way*d_range(angle/d_max(0.15,left-0.15),1.5,5);
    side:float64=1; if d_cos(c.roll)<0 side= -1;
    c.pitch_rate-=d_sin(c.pitch)*side*20*dt;
    if d_cos(c.pitch)*d_cos(c.roll)<0.2 c.vy=d_max(c.vy,0.3);
}
car_tumble :: (c:*Car,wanted:Car_Command) {
    m:=wanted;
    dt:float64=1.0/60;
    running:=c.driver && !c.engine_off;
    c.brake=m.hand || m.b*c.speed<0;
    powered:=running && m.b!=0 && !c.brake;
    if powered c.throttle=d_near(c.throttle,1,dt*30); else c.throttle=d_near(c.throttle,0,dt*10);
    // Free wheels let the engine rev.
    if powered c.rpm=d_near(c.rpm,1.07,dt*0.55);
    else { idle:float64; if running idle=c.k.idle/6000; c.rpm=d_near(c.rpm,idle,dt*0.3); }
    c.skid=false; c.boosting=false;
    aim:float64;
    if car_ride.steer && c.shift>=0 && c.driver {
        v:=d_abs(c.speed); most:=c.k.lock; if c.kind==CAR_CRUISER most=d_min(32,c.k.turn);
        aim= -m.a*d_min(most*D_PI/180,d_max(AIR_LOCK,d_atan((c.k.front-c.k.rear)*c.k.accel/d_max(1,v*v))));
    }
    c.steer=d_near(c.steer,aim,dt*2);
    if c.shift< -2 { car_flipping(c); if c.air!=2 return; }
    else if c.shift<0 {
        // Asleep. Pedals work a high-centred car toward open ground.
        if m.b!=0 && d_cos(c.roll)*d_cos(c.pitch)>0.5 && car_free(c) c.shift=0; else return;
    }
    // The owner asked that the boost keeps burning in the air. It pushes nothing there.
    c.boosting=powered && m.sprint && m.b>0;
    // A slow car on an edge settles instead of twitching against it.
    fast:=d_abs(car_ahead(c))>3; pull:float64;
    if powered && fast {
        limit:=c.k.velocity/3.6; if m.b<0 limit=c.k.reverse_limit;
        pull=m.b*d_range(0.45*(limit-d_abs(c.speed)),0,10);
    }
    wheels,upright,crash:=roll_step(c,c.brake,pull);
    car_wheel(c,car_ahead(c));
    c.travel=.[0,0,0,0];
    if crash>5 && crash>c.crash c.crash=crash;
    still:=d_abs(c.speed)+d_abs(c.vy)<0.25 && d_abs(c.pitch_rate)+d_abs(c.yaw_rate)+d_abs(c.roll_rate)<0.25;
    if c.shift< -7.5 return;
    if c.shift> -2 { if still c.shift+=dt; else c.shift=0; }
    spin:float64=1.2; if fast spin=1.8;
    if upright>0.75 && (wheels>=3 || c.shift>0.5) && d_abs(c.roll_rate)+d_abs(c.pitch_rate)<spin {
        ok,ground,grade,bank:=car_stand(c,c.x,c.z,c.angle);
        reach:float64=0.3; if fast reach=0.12;
        // The damped springs of the driving model take a landing better than the wheels do.
        away:=c.vy-car_ahead(c)*grade-c.lateral*bank; most:float64=1.6; if fast && car_ride.jump>0 { reach=0.2; if away<0 most=3.5; }
        if ok && d_abs(ground-c.y)<reach && d_abs(away)<most &&
           d_abs(d_atan(grade)-atan2_fn(d_sin(c.pitch),d_cos(c.pitch)))<0.3 {
            c.angle,c.pitch,c.roll=roll_near(c.angle,c.pitch,c.roll,c.angle,0,0);
            tight:=c.shift< -2 && !car_room(c,c.x,c.z); c.air=0; c.shift=0; // after a flip
            if tight car_upright(c);
            return;
        }
    }
    if c.shift>0.6 {
        c.speed=0; c.lateral=0; c.vy=0; c.pitch_rate=0; c.yaw_rate=0; c.roll_rate=0; c.shift= -1;
    }
}

// Rear contact patches of the previous tick, including suspension travel.
car_rear_grass :: (c:*Car)->float64 {
    total:float64;
    for i:0..1 {
        u:=c.k.half; travel:=c.travel[0]; if i { u= -u; travel=c.travel[2]; }
        x,z:=car_out(c.angle,u,c.k.rear);
        if car_grass(c.x+x,c.y+c.k.rear*d_sin(c.pitch)+u*d_sin(c.roll)+travel,c.z+z) total+=0.5;
    }
    return total;
}
// Jeep, pickup and ATV. Track the rear axle at parking speed. As the tires
// load up, rotate the incoming travel direction into the new body frame and
// bleed off slip. All memory lives in the replicated pose.
car_axle :: (c:*Car,v:float64,target:float64,grass:float64,hand:bool,pulling:bool,boost:bool,steering:float64,ratio:float64,powered:bool) {
    dt:float64=1.0/60; jeep:=c.kind==CAR_JEEP; pickup:=c.kind==CAR_TRUCK; atv:=c.kind==CAR_ATV;
    catching:=steering*c.yaw_rate>0;
    previous:=c.yaw_rate;
    plain:=!hand && !boost && c.speed>0;
    rolling,normal,quad_turn,quad_release,coast,drifting:float64;
    if jeep && powered && plain rolling=d_sat((v-9)/6);
    if pickup && powered && plain normal=d_sat((v-8)/5);
    slide:=d_sat((ratio-0.12)/0.30)*d_sat((v-4)/6);
    if atv && plain quad_turn=d_sat((v-8)/5);
    if atv && !powered && !hand && steering==0 quad_release=d_sat((v-9)/4);
    response:=c.k.response*(1-0.70*normal);
    if jeep && !powered && !hand && steering==0 coast=d_sat((v-11)/3)*d_sat((ratio-0.20)/0.11);
    letting:=pickup && !hand && !powered && steering==0;
    if letting drifting=d_sat((v-7)/3)*d_sat((ratio-0.10)/0.18)*d_sat((20-v)/3);
    if atv && pulling && boost response=4.3;
    else if catching response*=1.4;
    else if hand { if pickup && boost response*=0.41; else response*=0.62; }
    else if steering==0 response/=1+slide*4+rolling*0.9+coast*0.35;
    if quad_turn>0 && powered response+=(5.7-response)*quad_turn;
    if atv && !powered && !hand && steering==0 {
        response+=6*d_sat((12-v)/2);
        decay:=2.45-0.57*d_sat((ratio-0.20)/0.1)+6*d_sat(1-d_abs(previous));
        response+=(decay-response)*quad_release;
    }
    if letting {
        response+=30*d_sat((0.20-ratio)/0.12);
        response+=(0.28+0.50*d_sat((13-v)/3)-response)*drifting;
    }
    c.yaw_rate+=(target-c.yaw_rate)*(1-d_exp(-dt*response));
    rate:=c.yaw_rate; speed:=c.speed;
    load:=d_sat((v-4)/10);
    grip:=c.k.response*(1-0.48*load)*(1-0.23*grass);
    rotation:=load*(1-0.22*rolling-0.58*normal);
    tracking:= -c.k.rear*rate*(1-load);
    if hand {
        strain:=d_sat((d_abs(rate)*v-8)/11);
        grip=c.k.grip*(1-0.24*grass); rotation=1; tracking=0;
        if pulling {
            // The front wheels still pull the path around under power.
            if boost grip*=0.55; else grip*=0.85;
            grip+=1.8*(1-strain);
            rotation=0.55;
            if boost { rotation=0.44; if jeep rotation=0.41; if pickup rotation=0.383; }
        }
    } else if steering==0 || catching {
        grip=c.k.response*(1.4-slide)*(1-0.72*rolling); if catching grip*=1.3;
    }
    if letting {
        grip+=25*d_sat((0.16-ratio)/0.1);
        grip+=(2.1+d_max(0,13-v)*0.6-grip)*drifting;
    }
    if atv && pulling && boost {
        grip*=1-(0.43+0.25*grass)*d_sat(ratio/0.5); rotation=0.53;
    } else if quad_turn>0 {
        recovery:float64=7.0; if steering==0 recovery=3.8+5*d_sat((0.27-ratio)/0.12);
        grip+=(recovery-grip)*quad_turn;
    }
    if normal>0 && steering==0 grip*=1-0.65*normal;
    if coast>0 grip+=(1.6+1.4*d_sat((16-v)/2)-grip)*coast;
    slip:=d_asin(d_range(c.lateral/d_max(0.01,v),-1,1))-rate*dt*rotation;
    aligned:=d_asin(d_range(tracking/d_max(0.01,d_abs(speed)),-0.6,0.6));
    angle:=aligned+(slip-aligned)*d_exp(-dt*grip);
    c.lateral=d_abs(speed)*d_sin(d_range(angle,-1.15,1.15));
    if atv && powered && d_abs(rate)>d_abs(previous) {
        lead:=quad_turn*2.85; if pulling && boost lead=1.5;
        c.lateral+=(rate-previous)*lead;
    } else if (jeep || pickup) && d_abs(rate)>d_abs(previous) {
        lead:=rolling*2.6+normal*3.25;
        if pulling && boost { lead=1.2; if pickup lead=1.55; }
        c.lateral+=lead*(rate-previous);
    }
}

car_step :: (c:*Car,m:Car_Command) {
    // Below a big road after all, by a fall or a push. Back on top of it.
    over:=road_over(c.x,c.y,c.z); if over!=WALK_NONE { c.y=over; c.vy=d_max(c.vy,0); }
    if c.air==2 { car_tumble(c,m); return; }
    dt:float64=1.0/60; police:=c.kind==CAR_CRUISER; jeep:=c.kind==CAR_JEEP; pickup:=c.kind==CAR_TRUCK; atv:=c.kind==CAR_ATV;
    curved:=!police; idle:=c.k.idle/6000;
    speed:=c.speed; v:=d_abs(speed); rate0:=d_abs(c.yaw_rate);
    hand:=m.hand; reverse:=m.b<0; brake:=m.b*speed<0; on:=!c.engine_off;
    powered:=m.b!=0 && !brake && (!hand || m.b>0) && on;
    pulling:=powered && hand;
    boost:=m.sprint && m.b>0 && on;
    turbo:=police && boost && !hand && speed>=0;
    coasting:=m.b==0 && !hand && speed>=0 && on;
    freewheel:=police && coasting;
    // In a slide the driven wheels see only the forward part of path speed.
    wheel:=v; if freewheel wheel=car_ahead(c);
    gear:=c.gear; if gear<1 gear=1;
    low:=freewheel && gear==1;
    if police && gear==1 && !freewheel c.shift=0;
    shifts:=float64.[0,11.75,19.65,25.65,0]; ups:=float64.[0,4.95,11.25,15.6,15.6]; downs:=float64.[0,3.9,3.9,9,13.7];
    up:=ups[gear]; down:=downs[gear];
    if curved { up=c.k.curve[gear][0]; if gear>1 down=c.k.curve[gear-1][0]*0.8; }
    if police && pulling {
        if gear==2 up=11.5; else if gear==3 up=19.3;
        if gear==4 { down=16.2; if !boost down+=2.9*d_min(1,rate0); }
        else if gear==3 down=11.2;
    } else if turbo || freewheel {
        up=shifts[gear];
        if freewheel {
            coasts:=float64.[0,0,5.25,9.35,16]; down=coasts[gear];
            if gear==3 down+=d_min(0.8,d_abs(c.lateral)*0.15);
        }
    } else if gear==2 up-=d_min(1.5,rate0);
    if coasting && c.k.down[gear]>0 down=c.k.down[gear];
    if gear<c.k.gears && wheel>=up {
        times:=float64.[0,0.325,0.13,0.06,0];
        c.shift=times[gear]; if curved c.shift=c.k.curve[gear][1];
        gear+=1;
    } else if gear>1 && wheel<down {
        gear-=1; c.shift=0; if freewheel && gear==1 c.shift=0.6;
    }
    c.gear=gear;
    engaging:=hand && !c.brake;
    c.brake=brake || hand;
    grass:float64;
    if c.air==0 && speed>9 {
        grass=car_rear_grass(c)*d_min(1,(speed-9)/9);
        if police && pulling {
            // The powered curves already include the farm surface. Without
            // boost, carry an existing fast skid into the brake.
            threshold:=2.5-1.7*d_sat((speed-19.5)/1.7);
            if boost grass=0; else grass*=d_sat((speed-15)/4)*d_sat((d_abs(c.lateral)-threshold)/1.5);
        }
    }
    ratio:=d_abs(c.lateral)/d_max(1,v);
    shallow,rolling,loose,unwind,recovery,tight,skid:float64;
    if police && pulling && !boost shallow=d_sat((20-v)/2)*d_sat((0.11+0.014*d_max(0,17-v)-ratio)/0.035);
    if police && !hand rolling=d_sat((speed-9)/7);
    if police loose=grass*(1-rolling);
    if freewheel && m.a==0 unwind=d_sat((v-16)/3);
    // With all keys up the cruiser keeps rotating until the rear tires grip
    // again. Derive this from replicated motion, including on replay.
    if police && !hand && m.a==0 && m.b==0 && speed>0 {
        slip:=d_sat((ratio-0.18)/0.12);
        recovery=slip*d_sat((v-4)/4);
        if c.yaw_rate*c.lateral<0 {
            tight=d_sat((6*rate0-v)/3)*d_sat((ratio-0.10)/0.10);
            recovery=d_max(recovery,tight); skid=slip*d_sat(7-v);
        }
    }
    c.boosting=boost && powered;
    if powered c.throttle=d_near(c.throttle,1,dt*30); else c.throttle=d_near(c.throttle,0,dt*10);
    limit:=c.k.velocity/3.6;
    if reverse limit=c.k.reverse_limit; else if boost limit=c.k.boost;
    if brake c.pedal=d_near(c.pedal,1,dt*5); else c.pedal=d_near(c.pedal,0,dt*5);
    ratios:=c.k.ratios[gear]; if reverse ratios=c.k.reverse;
    rpm:=v*ratios*0.0049; rise:float64;
    if police && brake && speed>0 {
        // The January cruiser lost revs under braking, with short downshift
        // rises near 18, 11 and 5 m/s.
        rpm=640*d_max(0,v-0.55);
        if v>18 rpm=165*v; else if v>11 rpm=200*v; else if v>5 rpm=322*v;
        rpm=d_max(idle,rpm/6000);
    } else if police && pulling {
        forward:=car_ahead(c);
        if gear==4 { rpm=172; if boost rpm=182; rpm=d_range(forward*rpm,2100,3750)/6000; }
        else if gear==3 { rpm=d_max(2100,forward*213-300*ratio); if boost rpm=d_max(3000,forward*213-1000*ratio); rpm/=6000; }
        else rpm=d_range(forward*385,d_min(3100,2280+120*v),3550)/6000;
    } else if turbo {
        bands:=float64.[0,940,405,244,203]; rpm=d_max(0.86,v*bands[gear]/6000);
    } else if freewheel {
        bands:=float64.[0,930,400,240,200]; k:=bands[gear];
        if gear>=3 k-=recovery*d_range((wheel-9)*18,0,75);
        rpm=d_max(idle,wheel*k/6000);
        if gear==1 {
            rpm=d_min(rpm,0.55);
            if c.shift>0 {
                goal:=(2860+550*d_sin((0.6-c.shift+dt)*D_PI*12))/6000;
                rpm+=d_sat((wheel-3.3)/0.4)*d_min(1,c.shift*12)*(goal-rpm);
            }
        }
    } else if coasting && c.k.coast[gear][2]>0 {
        line:=c.k.coast[gear]; rpm=d_range(line[0]+line[1]*v,idle*6000,line[2])/6000;
    } else if curved && powered && !reverse && !hand && !boost {
        // The longer shifts interrupt acceleration before RPM falls.
        line:=c.k.rev[gear]; prior:=c.k.rev[gear-1];
        if prior[2]>0 && c.shift>c.k.curve[gear-1][1]-prior[2] line=prior;
        rpm=(line[0]+line[1]*v)/6000;
        if gear==1 rise=c.k.rise;
    } else if powered {
        if police && !reverse {
            if gear==1 || (gear==2 && c.shift>0.12) rpm=0.74+0.033*v;
            else if gear==2 rpm=0.47+0.031*v; else if gear==3 rpm=0.29+0.028*v; else rpm=0.32+0.0215*v;
        } else {
            if gear==1 rpm=0.77+0.044*v; else if gear==2 rpm=0.44+0.042*v;
            else if gear==3 rpm=0.34+0.03*v; else rpm=0.38+0.023*v;
        }
    } else if c.driver && on rpm=d_max(idle,rpm);
    follow:float64=15.0; if low && gear==1 follow=48;
    top:float64=1.0; if turbo top=1.65;
    delta:=(d_range(rpm,0,top)-c.rpm)*d_min(1,dt*follow);
    if police && pulling && boost && gear==4 delta=d_max(delta,-0.72*dt);
    if rise>0 delta=d_min(delta,rise*dt/6000);
    c.rpm+=delta;
    if c.air==0 {
        drag:=c.k.drag+d_max(0,3.5-v)*1.65;
        if jeep {
            drag+=d_max(0,3.5-v)*1.55;
            if coasting drag-=0.52*d_sat((14-v)/3)*d_sat((v-2)/2);
        }
        if pickup {
            if speed<0 drag+=0.4; else if coasting drag-=0.28*d_sat((11-v)/2);
            k:float64=1.6; if speed<0 k=0.4;
            drag+=d_max(0,3.5-v)*k;
        }
        if atv && speed<0 drag=1.41+0.11*v+d_max(0,3.5-v)*2.05;
        fast:float64; if police && speed>0 fast=d_sat((v-13)/4);
        drag+=0.39*fast*d_sat((27-v)/2)*d_sat(1-rate0*5-ratio*18);
        if !powered {
            service:=c.k.service; if police service=10.7+0.17*fast;
            stop:=drag+(service-drag)*c.pedal;
            if hand && !engaging stop=14.98;
            speed=d_near(speed,0,dt*stop);
        } else if pulling {
            balance:=brake_speed(c,boost); k:float64=0.62; if boost k=0.67;
            speed+=(balance-v)*k*c.throttle*dt;
        } else {
            accel:float64;
            if reverse && atv accel=d_min(16.3,2.20*(limit-v));
            else if reverse { most:float64=15.6; if pickup most=17.5; accel=d_min(most,5.4*(limit-v)); }
            else if curved { g:=c.k.curve[gear]; accel=d_max(g[4],g[2]-g[3]*v); }
            else if gear==1 accel=15.6-1.25*v;
            else if gear==2 accel=15.15-0.74*v;
            else if gear==3 accel=11.2-0.34*v;
            else if v<22.6 accel=12.68-0.445*v;
            else if v<26.5 accel=2.5-0.565*(v-22.6);
            else accel=d_max(0.10,0.26-0.19*(v-26.5));
            if c.shift>0 && !reverse {
                if curved accel=0.55; else if gear==2 accel=1.55; else if gear==3 accel=2.2; else accel=3.8;
            }
            if boost {
                // Shift+W keeps pulling through the unboosted shift pauses.
                if jeep { if v<7 accel=28.2-2.02*v; else accel=d_min(14.1-0.39*v,3.5*d_max(0,limit-v)); }
                else if pickup { if v<7 accel=28.3-1.9*v; else accel=d_min(11.9-0.36*v,2.7*d_max(0,limit-v)); }
                else if atv {
                    if v<7 accel=28-1.95*v; else if v<9 accel=7.4; else if v<12 accel=13.1;
                    else accel=d_min(14.4-0.38*v,1.8*d_max(0,limit-v));
                } else if v<7 accel=28.2-2.02*v;
                else if v<22 accel=14.57-0.25*v;
                else if v<28.5 accel=8.7-0.75*(v-22);
                else if v<29.14 accel=2; else accel=0.12;
            }
            if reverse && !atv accel*=c.k.power;
            step:=c.throttle*accel; if v>limit step=drag;
            speed=d_near(speed,m.b*limit,dt*step);
        }
        // Cornering loss rises with lateral acceleration and tire slip.
        scrub:=rate0*v*d_min(0.30,d_min(0.027*v,0.24+0.02*d_abs(v-11)));
        if pulling {
            loss:=0.23+0.55*ratio; if boost loss=0.13+0.57*ratio;
            if jeep && boost loss=0.25+0.09*ratio;
            if atv && boost loss=0.18+0.37*ratio;
            if police { loss=0.06+1.72*ratio+shallow*(0.115+0.25*d_sat((12-v)/4)); if boost loss=0.13+0.63*ratio; }
            scrub=rate0*v*loss;
        } else if curved && powered && !reverse {
            k:float64=0.72; if boost k=0.60; else if atv k=0.79;
            scrub*=(k+d_min(0.45,ratio*2))*(1-0.15*grass);
        } else if police && boost scrub*=0.81-0.28*d_sat((v-28)/1.2);
        else if police && powered && !reverse && v>16 scrub*=1-0.58*d_sat((v-16)/5)*d_sat(1-ratio/0.085);
        else if c.shift>0 && gear>1 scrub*=0.4;
        scrub*=1-0.35*loose;
        scrub*=1-0.65*unwind*d_sat((26-v)/5);
        if (jeep || pickup) && coasting && m.a==0 { k:float64=8.1; if pickup k=5.4; scrub+=k*ratio; }
        if atv && coasting && m.a==0 {
            swing:=d_sat((ratio-0.18)/0.10);
            scrub=scrub*(0.53+0.47*swing)+8.5*d_max(0,ratio-0.12)*swing;
        }
        loss:=19*ratio;
        if tight>0 loss+=tight*(1.75*d_abs(c.yaw_rate*c.lateral)-loss);
        scrub+=d_max(recovery,skid)*(d_min(13,loss)-scrub);
        speed=d_near(speed,0,scrub*dt);
        if d_abs(speed)>0.05 speed-=d_sin(c.pitch)*16*dt;
    }
    c.shift=d_max(0,c.shift-dt);
    if m.b==0 && d_abs(speed)<0.12 speed=0;
    acceleration:=(speed-c.speed)/dt;
    c.speed=speed;
    lock:=c.k.lock; if police lock=d_min(32,c.k.turn); lock*=D_PI/180;
    steer_limit,cap:float64;
    if curved {
        grip:=c.k.accel; if pickup && powered && !hand && !boost grip=c.k.rolling;
        if atv && powered && !boost && !hand grip=26.1;
        cap=d_min(c.k.yaw,grip/d_max(1,v));
        steer_limit=d_min(lock,d_atan((c.k.front-c.k.rear)*cap/d_max(1,v)));
    } else {
        f:=d_max(0,v-8); g:=d_max(0,v-13);
        steer_limit=lock/(1+0.017*(f*f)-0.009*(g*g));
        cap=d_min(1.56,18.6/d_max(1,v)); if hand cap*=1.38;
    }
    // Fast self-centering ends at straight ahead. On a rapid A/D change only
    // the remainder of this tick can wind on opposite lock.
    steer_time:=dt; returning:=m.a==0 || m.a*c.steer>0;
    if returning { steer_time=d_max(0,dt-d_abs(c.steer)/3); c.steer=d_near(c.steer,0,3*dt); }
    slew:float64;
    if curved slew=d_min(c.k.turn*D_PI/180,steer_limit*12)+steer_limit*2+d_abs(c.steer)*4;
    else slew=lock+d_max(0,10-v)*0.36+d_abs(c.steer)*7;
    c.steer=d_near(c.steer,-m.a*steer_limit,steer_time*slew);
    gain:float64=1.0; if hand gain=1+0.32*d_sat((v-6)/10);
    if curved {
        gain=1;
        if hand { k:float64=0.34; if boost { if jeep k=0.21; if pickup k=0.22; } gain=1+k*d_sat((v-4)/8); }
        if atv && pulling && boost gain=1.71;
        cap*=gain;
    } else if pulling {
        if boost { cap=d_min(1.83,25/d_max(v,1)); gain=1.4; }
        else {
            spin:=d_sat((10-v)/3)*d_sat((v-3)/3)*d_sat((ratio-0.12)/0.10);
            spin+=shallow*(0.42*d_sat((11-v)/4)-spin);
            cap=d_min(1.58+1.22*spin,20.1/d_max(1,v)); gain=1.4*(1+spin);
        }
    } else if powered && !reverse && v>16 {
        cap+=d_sat((v-16)/4)*(0.83-0.003*d_max(0,v-22)-cap);
        gain=1+0.27*d_sat((v-24)/5);
    }
    cap*=1+0.25*loose;
    target:=d_range(speed*d_tan(c.steer)*gain/(c.k.front-c.k.rear),-cap,cap);
    if c.air==0 {
        if curved car_axle(c,v,target,grass,hand,pulling,boost,m.a,ratio,powered);
        else car_rear(c,m,v,target,grass,ratio,rolling,loose,unwind,recovery,tight,shallow,powered,pulling,boost,returning);
    }
    c.lateral=d_range(c.lateral,-d_abs(speed),d_abs(speed));
    hard:float64=12.0; if c.skid hard=9;
    loaded:=police && d_abs(c.yaw_rate)*v>hard;
    c.skid=v>4 && c.air==0 && (hand || loaded || d_abs(c.lateral)>2.5);
    vx,vz:=car_out(c.angle+c.yaw_rate*dt*0.5,c.lateral,car_ahead(c));
    car_travel(c,m,vx,vz,acceleration,speed);
}
// Handbrake equilibrium speed with the engine pulling.
brake_speed :: (c:*Car,boost:bool)->float64 {
    if c.kind==CAR_CRUISER { if boost return 26.2; return 11.7; }
    if boost return c.k.turbo; return c.k.brakes;
}
// The cruiser's rear axle.
car_rear :: (c:*Car,m:Car_Command,v:float64,target:float64,grass:float64,ratio:float64,rolling:float64,loose:float64,unwind:float64,
             recovery:float64,tight:float64,shallow:float64,powered:bool,pulling:bool,boost:bool,returning:bool) {
    dt:float64=1.0/60; speed:=c.speed; previous:=c.yaw_rate; hand:=m.hand; forward:=m.b>0;
    // A partially loaded slide can recover before the rear swings through.
    catch_up:=recovery*d_sat((v-14.8)/1.2)*d_sat((0.51-ratio)/0.045)*d_sat((1.55-d_abs(previous))/0.25);
    response:float64=6.0; if returning response=12; response=21-grass*response;
    if pulling { response=7; if boost response=5; } else if powered && boost response=28;
    if unwind>0 {
        damping:=2.8+0.7*d_max(0,v-20)+15*d_max(0,1-d_abs(previous)/0.25);
        response+=(damping-response)*unwind;
    }
    if recovery>0 {
        damping:=d_max(0.25,0.38*(20.4-v-10*ratio))*(1-0.35*tight);
        response+=(damping-response)*recovery+catch_up*1.1;
    }
    c.yaw_rate+=(target-c.yaw_rate)*(1-d_exp(-dt*response));
    turn:=c.yaw_rate*dt; incoming:=c.lateral;
    // The centre moves into the turn ahead of the rear axle at low speed. As
    // grip saturates, lateral inertia carries it out instead.
    f:=d_max(0,v-3); desired:=c.yaw_rate*d_range(2.04-0.019*(f*f),-0.68,2.05);
    if recovery>0 {
        slip:=d_asin(d_range(incoming/v,-1,1))-turn;
        grip:=d_max(0.8,10-0.4*v-6*ratio)+catch_up*1.38;
        c.lateral=speed*d_sin(d_range(slip*d_exp(-dt*grip),-1.15,1.15));
    } else if pulling {
        slip:=d_asin(d_range(incoming/d_max(v,0.01),-1,1));
        load:=d_sat((d_abs(c.yaw_rate)*v-13)/10);
        grip:float64=1.35; fraction:float64=0.54;
        if boost { grip=0.4; fraction=0.26+0.20*d_sat((v-14)/6); }
        slip=slip*d_exp(-dt*(grip+2*(1-load)))-turn*(fraction-shallow*(0.17+0.55*d_sat((11-v)/5)));
        c.lateral=speed*d_sin(d_range(slip,-1.15,1.15));
    } else if hand {
        c.lateral=(c.lateral*d_cos(turn)-car_ahead(c)*d_sin(turn))*d_exp(-dt*c.k.grip);
    } else {
        slip:=d_sat(d_abs(c.lateral-desired)/d_max(1,v)*4);
        grip:=22-(10+4*d_min(1,v/15))*slip;
        c.lateral+=(desired-c.lateral)*(1-d_exp(-dt*grip));
    }
    drift:=d_sat((v-9)/10);
    // Rolling tires still track on grass. Blend back to full slide between 7
    // and 10 degrees of slip, or immediately under Space.
    surface:=grass*(1-0.8*rolling*d_sat((0.18-ratio)/0.06));
    part:float64=0.74; if hand part=0.36; else if m.a==0 part=0.55;
    slide:=surface+(1-surface)*drift*part;
    if powered && forward && !hand slide+=(0.19*d_sat((v-24)/4)-0.08)*d_sat((v-14)/6)*(1-surface);
    if pulling slide=grass; else if recovery>0 slide=0;
    if slide>0 {
        slip:=d_asin(d_range(incoming/v,-1,1))-turn;
        grip:float64=3.45; if m.a==0 grip=4.7; if hand grip=c.k.grip*0.68;
        if rolling>0 && m.a!=0 grip+=rolling*grass*d_range((ratio-0.14)*70,0,8);
        sliding:=speed*d_sin(d_range(slip*d_exp(-grip*dt),-1.15,1.15));
        c.lateral+=slide*(sliding-c.lateral);
    }
    if powered && forward && d_abs(c.yaw_rate)>d_abs(previous) {
        from:float64=13.0; arm:=c.k.front-c.k.rear; if pulling { from=8; arm=c.k.front+shallow*0.95; }
        c.lateral+=d_sat((v-from)/4)*(1-loose)*(c.yaw_rate-previous)*arm;
    }
}
car_travel :: (c:*Car,m:Car_Command,vx0:float64,vz0:float64,acceleration:float64,speed:float64) {
    vx:=vx0; vz:=vz0;
    r:=car_advance(c,c.yaw_rate,acceleration,vx,vz);
    if r.moved return;
    if r.launched {
        // January's cars leave the ground with little spin, whatever the bump.
        c.pitch_rate=d_range(c.pitch_rate,-0.6,0.6); c.roll_rate=d_range(c.roll_rate*0.45,-0.6,0.6);
        car_topple(c,vx,vz,0);
        // The driving model turns about level axes, the rigid body about its own.
        pitching:=c.pitch_rate; turning:=c.yaw_rate; rolling:=c.roll_rate;
        sr:=d_sin(c.roll); cr:=d_cos(c.roll); sp:=d_sin(c.pitch); cp:=d_cos(c.pitch);
        c.pitch_rate=pitching*cr-turning*cp*sr;
        c.yaw_rate=pitching*sr+turning*cp*cr;
        c.roll_rate=rolling+turning*sp;
        car_tumble(c,m); return;
    }
    if r.banked && (d_abs(r.bank)>0.65 || d_abs(speed)>3) {
        // Nose or tail over an edge falls straight. A side bank rolls downhill.
        spin:float64; if d_abs(r.bank)>0.65 spin=d_range(r.bank,-1.5,1.5)*2;
        car_topple(c,vx,vz,spin); return;
    }
    impact:float64; moved:=false;
    if r.normal {
        impact=d_max(0,-(vx*r.nx+vz*r.nz));
        side:=car_into(c.angle,r.nx,r.nz);
        if r.high>0.5 && impact>5 && d_abs(side)>0.35 {
            car_topple(c,vx+impact*r.nx,vz+impact*r.nz,-side*impact*0.45);
            c.crash=d_max(c.crash,impact); return;
        }
        vx+=impact*r.nx; vz+=impact*r.nz;
        // A diagonal contact must never turn forward drive into reverse.
        skip1,along:=car_into(c.angle,vx,vz);
        if along*speed<0 || vx*vx+vz*vz<0.04 { vx=0; vz=0; }
        moved=car_advance(c,0,acceleration,vx,vz).moved;
    }
    c.yaw_rate=0;
    if moved {
        side,ahead:=car_into(c.angle,vx,vz);
        c.speed=d_sqrt(vx*vx+vz*vz); if ahead<0 c.speed= -c.speed;
        c.lateral=side;
    } else {
        if r.solid impact=d_abs(speed);
        c.speed=0; c.lateral=0; c.skid=false;
        // A refused move must not freeze the suspension below the road.
        car_advance(c,0,0,0,0,true);
        if m.b!=0 && c.air!=2 car_free(c);
    }
    c.crash=d_max(c.crash,impact);
}
