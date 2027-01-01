// Vehicles. Ids are indices into net_vehicles. Seats in priority order,
// occupants are one-based peer ids. The step code lives in car_drive.jai,
// the fleet and its surroundings in car_world.jai.
Vehicle_Action :: struct {
    interact,engine,siren,horn,handbrake:bool;
    seat:u8;
}
// Names follow game/vehicle.lua. rpm is normalized to 6000. air is 0 on the
// wheels, 1 on stretched springs and 2 for the rigid body in rollover.jai.
Vehicle_Frame :: struct {
    id:u16; kind:u8;                 // kind 0 is an empty slot
    air:u8;
    gear,engine_off:u8;
    bailed:u8;                       // last driver out, who predicts the coast
    paint:u8;                        // finish of its first driver to bring one, kept for the match
    occupants:[5]u32;
    damage,burn,wreck_ticks:u32;
    x,y,z,angle,pitch,roll,speed,lateral,steer,spin,vy:float;
    shift,rpm,throttle,pedal,yaw_rate,pitch_rate,roll_rate:float;
    travel:[4]float;                 // left rear, left front, right rear, right front
    tank:float64;
    brake,siren,skid,horn,boost:bool;
    dx_error,dz_error:float;
    starter,hotwire,refueler,refuel_ticks:u32;
    refuel_stored:bool;
}
// The vehicle and interior of the player being stepped, or slot 1 on foot.
net_vehicle:*Vehicle_Frame; // set by vehicle_select
Vehicle_Ride :: struct { car:u16; seat:u8; }
net_rides:[NET_SLOTS+1]Vehicle_Ride;          // by peer id
vehicle_init :: (state:*Vehicle_Frame,kind:int=CAR_CRUISER) {
    id:=state.id;
    state.*=.{}; state.id=id; state.kind=cast(u8)kind;
    state.gear=1; state.tank=7500;
    vehicle_place(state,LAND_X,LAND_Z,0,0);
}
// Settle on the ground at one spot. False leaves the car floating there.
vehicle_place :: (state:*Vehicle_Frame,x:float,z:float,level:float,angle:float)->bool {
    state.x=x; state.z=z; state.y=walk_ground(x,z,level); state.angle=angle; state.pitch=0; state.roll=0;
    state.dx_error=0; state.dz_error=0; state.travel=.[0,0,0,0];
    c:Car; car_load(*c,state,state.id);
    ok,ground,grade,bank:=car_stand(*c,x,z,angle);
    if !ok return false;
    state.y=cast(float)ground; state.pitch=cast(float)d_atan(grade); state.roll=cast(float)d_atan(bank);
    return true;
}
vehicle_seat :: (id:u32,state:*Vehicle_Frame)->int {
    if id && state for i:0..4 if state.occupants[i]==id return i+1;
    return 0;
}
vehicle_ride :: (id:u32)->*Vehicle_Frame,int {
    if !id || id>=net_rides.count || !net_rides[id].car return null,0;
    r:=net_rides[id];
    return *net_vehicles[r.car],r.seat;
}
vehicle_seated :: (id:u32)->bool { return id && id<net_rides.count && net_rides[id].car!=0; }
vehicle_occupy :: (id:u32,state:*Vehicle_Frame,seat:int) {
    if vehicle_seat(id,state) { left:=vehicle_seat(id,state)==1; vehicle_release(id,state); if left state.engine_off=0; }
    fleet_wake(state);
    state.occupants[seat-1]=id;
    if id<net_rides.count net_rides[id]=.{state.id,cast(u8)seat};
    if seat==1 { state.engine_off=1; state.bailed=0; }
}
vehicle_release :: (id:u32,state:*Vehicle_Frame) {
    seat:=vehicle_seat(id,state);
    if !seat return;
    if seat==1 { state.starter=0; state.hotwire=0; }
    if state.refueler==id cargo_stop_refuel(state);
    state.occupants[seat-1]=0;
    if id<net_rides.count net_rides[id]=.{};
}
// After a snapshot or a reset.
vehicle_rides :: () {
    for *r:net_rides r.*=.{};
    for i:0..fleet_count-1 {
        v:=*net_vehicles[fleet_ids[i]];
        for id:v.occupants if id && id<net_rides.count net_rides[id]=.{v.id,cast(u8)(it_index+1)};
    }
}
vehicle_select :: (id:u32) {
    car:=vehicle_ride(id);
    if !car && id for i:0..fleet_count-1 if cast(u32)net_vehicles[fleet_ids[i]].bailed==id car=*net_vehicles[fleet_ids[i]];
    if !car car=*net_vehicles[1];
    net_vehicle=car; cargo_select(car.id);
}

// Float helpers shared by the rest of the game.
car_max :: (a:float,b:float)->float { if a>b return a; return b; }
car_min :: (a:float,b:float)->float { if a<b return a; return b; }
car_range :: (a:float,lo:float,hi:float)->float { return car_max(lo,car_min(hi,a)); }
car_sin :: (a:float)->float { return cast(float)sin_fn(a); }
car_cos :: (a:float)->float { return cast(float)cos_fn(a); }
car_square :: (x:float)->float { return x*x; }
vehicle_offset :: (c:*Vehicle_Frame,u:float,h:float,v:float)->float,float,float {
    x:=u*car_cos(c.roll)-h*car_sin(c.roll);
    y:=u*car_sin(c.roll)+h*car_cos(c.roll);
    z:=v*car_cos(c.pitch)-y*car_sin(c.pitch);
    return c.x+x*car_cos(c.angle)+z*car_sin(c.angle),c.y+y*car_cos(c.pitch)+v*car_sin(c.pitch),c.z-x*car_sin(c.angle)+z*car_cos(c.angle);
}
vehicle_socket :: (c:*Vehicle_Frame,seat:int)->float,float,float {
    s:=car_kinds[c.kind].seats[seat-1];
    x,y,z:=vehicle_offset(c,s[0],s[1],s[2]);
    return x,y,z;
}
// Eye in the seat. The driver leans slightly toward the door.
vehicle_eye :: (c:*Vehicle_Frame,seat:int)->V3 {
    s:=car_kinds[c.kind].seats[seat-1]; if seat==1 s[0]+=0.065;
    x,y,z:=vehicle_offset(c,s[0],s[1]+0.78,s[2]);
    return .[x,y,z];
}
vehicle_heading :: (c:*Vehicle_Frame,seat:int)->float {
    if car_seat_back(c.kind,seat) return c.angle;
    return c.angle+cast(float)3.1415927;
}
vehicle_locate :: (p:*Walker,c:*Vehicle_Frame,seat:int) {
    x,y,z:=vehicle_socket(c,seat);
    p.x=x; p.ground=y-0.015; p.z=z; p.y=0;
}
vehicle_overturned :: (c:*Vehicle_Frame)->bool { return c.air==2 && car_cos(c.pitch)*car_cos(c.roll)<0.5; }
// Input to one chassis, with the authority's consequences.
vehicle_drive :: (state:*Vehicle_Frame,m:Motion_Input,hand:bool) {
    if net_patch walk_visit(net_patch,state.x,state.z,state.y); else walk_world=null;
    c:Car; car_load(*c,state,state.id);
    c.breaking=true;
    car_step(*c,.{m.side,m.forward,hand,m.sprint,m.ctrl});
    car_store(*c,state);
    if c.crash>4 vehicle_crash(state,cast(float)c.crash);
}
// Roll after the driver bails or switches seats. Once per world tick.
vehicle_coast :: (c:*Vehicle_Frame) {
    if !c.kind || c.occupants[0] || c.damage>=100000 return;
    c.horn=false; c.siren=false; c.boost=false; c.engine_off=0;
    c.starter=0; c.hotwire=0;
    if c.speed!=0 || c.lateral!=0 || c.vy!=0 || (c.air && c.shift!= -1) || walk_abs(c.pitch_rate)+walk_abs(c.roll_rate)+walk_abs(c.yaw_rate)>0.001 {
        vehicle_drive(c,.{},false);
        if walk_abs(c.lateral)<0.015 c.lateral=0;
        if walk_abs(c.vy)<0.001 c.vy=0;
    } else { c.brake=false; c.skid=false; c.rpm=0; c.throttle=0; c.pedal=0; c.bailed=0; }
}
// Something the driverless step would still change.
vehicle_moving :: (c:*Vehicle_Frame)->bool {
    return c.speed!=0 || c.lateral!=0 || c.vy!=0 || (c.air && c.shift!= -1) || c.rpm!=0 || c.throttle!=0 || c.pedal!=0 || c.skid || c.brake || c.bailed ||
           c.horn || c.siren || c.engine_off || c.starter || walk_abs(c.pitch_rate)+walk_abs(c.roll_rate)+walk_abs(c.yaw_rate)>0.001;
}
// town.reachable for a point the crosshair ray already met.
vehicle_reach :: (hand:[3]float64,cam:[3]float64,hit:[3]float64)->bool {
    d,e:[3]float64; for k:0..2 { d[k]=hit[k]-hand[k]; e[k]=hit[k]-cam[k]; }
    if d[0]*d[0]+d[1]*d[1]+d[2]*d[2]>HAND_REACH*HAND_REACH return false;
    if !walk_world return true;
    if !walk_line(cam,hit) || !walk_line(hand,hit) return false;
    a:=walk_panel_hit(cam,e,0.99); b:=walk_panel_hit(hand,d,0.99);
    return a<0 && b<0;
}
// car.target. The crosshair must rest on the car within reach of the hand.
// Returns a free seat, or -1 to push an overturned car.
vehicle_target :: (p:*Walker)->*Vehicle_Frame,int {
    if p.prone || p.y>0.1 return null,0;
    look:=walk_look(p); cx,cy,cz:=walk_camera(p);
    for i:0..fleet_count-1 {
        c:=*net_vehicles[fleet_ids[i]];
        if car_square(p.x-c.x)+car_square(p.z-c.z)>(HAND_REACH+3)*(HAND_REACH+3) || c.damage>=100000 continue;
        if c.air==2 && c.shift< -2 continue;
        slot:=0;
        if vehicle_overturned(c) slot= -1;
        else for s:0..car_kinds[c.kind].seat_count-1 if !c.occupants[s] { slot=s+1; break; }
        if !slot continue;
        t:=chassis_ray(c,.[cx,cy,cz],.[look[0]*EYE_REACH,look[1]*EYE_REACH,look[2]*EYE_REACH]);
        if t>=1 continue;
        cam:=float64.[cx,cy,cz]; hit:[3]float64;
        for k:0..2 hit[k]=cam[k]+EYE_REACH*look[k]*t;
        hand:=float64.[p.x,p.ground+p.y+1.5-0.56*p.crouch-1.2*p.flat,p.z];
        if vehicle_reach(hand,cam,hit) return c,slot;
    }
    return null,0;
}
// The whole route from the seat to the dismount point must be clear.
vehicle_exit_clear :: (c:*Vehicle_Frame,x:float,y:float,z:float)->bool {
    for i:0..fleet_count-1 {
        q:=*net_vehicles[fleet_ids[i]]; if q==c || q.damage>=100000 continue;
        if car_square(q.x-c.x)+car_square(q.z-c.z)>144 continue;
        k:=*car_kinds[q.kind];
        u,v:=car_into(q.angle,cast(float64)c.x-q.x,cast(float64)c.z-q.z); a,b:=car_into(q.angle,cast(float64)x-q.x,cast(float64)z-q.z);
        lo:=float64.[-(k.width+0.24),q.y-1.7,-(k.length+0.24)]; hi:=float64.[k.width+0.24,q.y+k.roof,k.length+0.24];
        s:=float64.[u,c.y,v]; d:=float64.[a-u,cast(float64)y-c.y,b-v]; near:float64=0; far:float64=1;
        for j:0..2 {
            if d_abs(d[j])<0.000000001 { if s[j]<lo[j] || s[j]>hi[j] far= -1; continue; }
            t0:=(lo[j]-s[j])/d[j]; t1:=(hi[j]-s[j])/d[j]; if t0>t1 { t:=t0; t0=t1; t1=t; }
            near=d_max(near,t0); far=d_min(far,t1);
        }
        if near<=far return false;
    }
    return vehicle_exit_line(c,x,y,z);
}
// Every ordinary way out is blocked. The nearest place around the car where
// somebody can stand, beginning at the rider's own side. The first round wants
// no wall between it and the car, but passes over other cars. The second goes
// through walls to open sky only, so that nobody parks to get into a house.
EXIT_FAR :: 8.0; // the ground loaded around the car reaches 12 m
vehicle_body_reach :: (id:u32)->float { if vehicle_seated(id) return EXIT_FAR+4; return 3; } // whoever stands where a rider may step out
vehicle_exit_far :: (c:*Vehicle_Frame,side:float)->bool,float,float,float {
    for through:0..1 {
        reach:float=2.4;
        while reach<=EXIT_FAR+0.01 {
            for i:0..15 {
                turn:=cast(float)((i+1)/2)*cast(float)0.39269908; if i&1 turn= -turn;
                u:=reach*car_cos(turn); if side<0 u= -u;
                v:=reach*car_sin(turn);
                x:=c.x+u*car_cos(c.angle)+v*car_sin(c.angle);
                z:=c.z-u*car_sin(c.angle)+v*car_cos(c.angle);
                // A bank beside the car can lie above its wheels.
                for rise:float.[0,1.2,2.4] {
                    ok,y:=vehicle_exit_stand(c,x,c.y+rise,z); if !ok continue;
                    if through { if !vehicle_exit_open(x,y,z) continue; }
                    else if !vehicle_exit_line(c,x,y,z) continue;
                    return true,x,y,z;
                }
            }
            reach+=0.8;
        }
    }
    return false,0,0,0;
}
vehicle_exit_stand :: (c:*Vehicle_Frame,x:float,level:float,z:float)->bool,float {
    y:=walk_ground(x,z,level);
    if walk_world {
        s:=walk_step(x,z,0,0,level,1.74,false,false); if !s.ok || s.floor_y<c.y-3 return false,0;
        // Again from the floor itself, and clear of the walls around the body.
        s=walk_step(x,z,0,0,s.floor_y,1.74,false,false); if !s.ok return false,0;
        y=cast(float)s.floor_y;
        wall:=walk_crown(x,z,s.floor_y+0.36,s.floor_y+1.74); if wall return false,0;
    }
    return !vehicle_exit_taken(x,y,z) && !fleet_blocked(x,y,z,0),y;
}
vehicle_exit_taken :: (x:float,y:float,z:float)->bool {
    for i:0..walk_body_count-1 {
        q:=*walk_bodies[i]; dx:=q.x-x; dz:=q.z-z;
        if dx*dx+dz*dz<0.36 && d_abs(q.low-y)<1.8 return true;
    }
    return false;
}
vehicle_exit_open :: (x:float,y:float,z:float)->bool {
    if !walk_world return true;
    low:=cast(float64)y+0.45; top:=cast(float64)y+80;
    up:=walk_ray(x,low,z,top); down:=walk_ray(x,top,z,low); pane:=walk_roof(x,z,top,low);
    return up==WALK_NONE && down==WALK_NONE && pane<=low;
}
vehicle_exit_line :: (c:*Vehicle_Frame,x:float,y:float,z:float)->bool {
    if !walk_world return true;
    for h:float64.[0.44,1.32] {
        a:=float64.[c.x,c.y+h,c.z]; d:=float64.[cast(float64)x-c.x,cast(float64)y-c.y,cast(float64)z-c.z];
        if walk_segment(a,d,true)<1 return false;
        panel:=walk_panel_hit(a,d,1); if panel>=0 return false;
    }
    return true;
}
vehicle_exit_to :: (id:u32,p:*Walker,c:*Vehicle_Frame,x:float,y:float,z:float,drop:float,input:Motion_Input) {
    vehicle_release(id,c);
    // The empty chassis stays on the departing player's clock.
    if !c.occupants[0] && walk_abs(c.speed)>0.1 c.bailed=cast(u8)id;
    p.x=x; p.z=z; p.ground=y; p.y=drop; p.vy=0; p.side=0; p.forward=0; p.dx_error=0; p.dz_error=0;
    p.yaw=input.yaw; p.pitch=input.pitch; p.first_person=input.first_person;
}
// Always lets the rider out. The owner wants nobody caught in a car.
vehicle_exit :: (id:u32,p:*Walker,c:*Vehicle_Frame,seat:int,input:Motion_Input) {
    s:=car_kinds[c.kind].seats[seat-1];
    if net_patch walk_visit(net_patch,c.x,c.z,c.y); else walk_world=null;
    // First on-foot positions on the Z1 road. Try the opposite door before
    // searching along either side.
    distance:float=2.4; if c.kind==CAR_ATV distance=2;
    side:=distance; if s[0]<0 side= -side;
    if walk_abs(c.lateral)>2.5 { side=distance; if c.lateral>0 side= -side; }
    else if s[0]==0 && c.speed*c.yaw_rate>1 side= -distance;
    row:=s[2]; if seat==1 row=0;
    backup:float= -0.9; if seat>2 backup=0.25;
    for v:float.[row,backup,1.28,-1.55] for u:float.[side,-side] {
        x:=c.x+u*car_cos(c.angle)+v*car_sin(c.angle);
        z:=c.z-u*car_sin(c.angle)+v*car_cos(c.angle);
        level:=c.y+u*car_sin(c.roll)+v*car_sin(c.pitch);
        y:=walk_ground(x,z,level);
        if walk_world {
            h:=walk_height(x,z,level,WALK_NONE);
            // The ordinary walking probe only reaches 18 m below the door.
            if h==WALK_NONE h=walk_terrain(x,z);
            if h==WALK_NONE continue;
            y=cast(float)h;
        }
        if y>level+0.35 continue;
        drop:=car_max(0,level-y);
        if walk_world {
            knee:=cast(float64)y+0.45; top:=cast(float64)y+1.85+drop;
            up:=walk_ray(x,knee,z,top); if up!=WALK_NONE continue;
            pane:=walk_roof(x,z,top,knee); if pane>knee continue;
        }
        if vehicle_exit_taken(x,y,z) || fleet_blocked(x,y,z,c.id) || !vehicle_exit_clear(c,x,car_max(level,y),z) continue;
        // Release at the door height, even if the chassis is rising.
        vehicle_exit_to(id,p,c,x,y,z,drop,input);
        return;
    }
    ok,x,y,z:=vehicle_exit_far(c,side);
    if !ok {
        // Shut in on every side. The top of the car is always there.
        x=c.x; z=c.z; top:=walk_roof_of(c,x,z);
        y=c.y+cast(float)car_kinds[c.kind].roof; if top!=WALK_NONE y=cast(float)top;
    }
    vehicle_exit_to(id,p,c,x,y,z,0,input);
}
vehicle_wrap :: (a:float)->float {
    b:=a;
    while b>cast(float)3.1415927 b-=cast(float)6.2831853;
    while b< -cast(float)3.1415927 b+=cast(float)6.2831853;
    return b;
}
// optics.seated. Drivers turn freely. Others stayed inside their window until the
// owner released them on December 27, 2026. They now aim as on foot.
vehicle_look :: (p:*Walker,c:*Vehicle_Frame,seat:int,input:Motion_Input) {
    k:=*car_kinds[c.kind]; bounds:=k.chase[seat-1]; if input.first_person bounds=k.first[seat-1];
    rad:float=cast(float)0.017453292;
    p.first_person=input.first_person; p.yaw=vehicle_wrap(input.yaw);
    if seat>1 && walk_choices { p.pitch=car_range(input.pitch,-1.34,1.4); return; }
    p.pitch=car_range(input.pitch,-bounds[3]*rad,bounds[2]*rad);
    if seat==1 return;
    ahead:=vehicle_heading(c,seat);
    p.yaw=vehicle_wrap(ahead+car_range(vehicle_wrap(input.yaw-ahead),-bounds[1]*rad,bounds[0]*rad));
}
vehicle_fired:bool; // a passenger's round left along shot_ray
// One command for a player who is boarding, flipping, riding or leaving.
// Returns false when the command belongs to an ordinary walk.
vehicle_step :: (id:u32,input:Motion_Input,action:Vehicle_Action,p:*Walker,f:*Fighter=null,a:Game_Actions=.{})->bool {
    if !id return false;
    c,seat:=vehicle_ride(id); wanted:=a;
    if !seat {
        if !action.interact return false;
        look:=walk_glance(p,input);
        found,slot:=vehicle_target(*look);
        if !slot return false;
        if slot<0 {
            // From the roof, roll away from whoever is pushing.
            fleet_wake(found);
            side:=car_into(found.angle,cast(float64)p.x-found.x,cast(float64)p.z-found.z);
            found.shift= -10; found.roll_rate= -0.5; if side>0 found.roll_rate=0.5;
            return true;
        }
        c=found; seat=slot;
        vehicle_occupy(id,c,seat); vehicle_select(id);
        p.*=.{};
        if f { f.aim=false; if seat==1 gun_drop_reload(f); }
        wanted=.{};
    } else if c.damage>=100000 return false;
    else if action.interact { vehicle_exit(id,p,c,seat,input); return true; }
    else if action.seat>=1 && cast(int)action.seat<=car_kinds[c.kind].seat_count && !c.occupants[action.seat-1] {
        vehicle_occupy(id,c,action.seat); seat=action.seat;
        if f && seat==1 gun_drop_reload(f);
    }
    stopped:=cargo_stopped(c);
    if seat==1 {
        cargo_ignition(c,id,f,input.forward!=0,action.engine);
        if f && !c.paint && c.kind>CAR_CRUISER && f.stash.own[8+c.kind] c.paint=cast(u8)(f.stash.own[8+c.kind]-1);
        c.horn=action.horn;
        if action.siren && c.kind==CAR_CRUISER c.siren=!c.siren;
        vehicle_drive(c,input,action.handbrake);
        if c.damage>=100000 return true;
        if !c.engine_off {
            drain:=cast(float64)c.rpm*0.1;
            if c.boost drain*=4;
            c.tank-=drain;
            if c.tank<=0 { c.tank=0; c.engine_off=1; c.boost=false; }
        }
    }
    if c.refuel_ticks cargo_refuel_tick(c,id,f,stopped);
    vehicle_look(p,c,seat,input);
    vehicle_locate(p,c,seat);
    p.takeoff=0; p.slide_window=0; p.slide_jump=false; p.jump_tick=0; p.fall_tick=0;
    if !f return true;
    // No seated clip holds a bow or a blade.
    if !f.holstered && gun_number(f.slot)>=GUN_BOW { gun_equip(f,p,false,0); f.switch_queue=0; }
    if !car_can_fire(c.kind,seat) {
        // Both hands stay on the wheel, or inside the cabin.
        sight_reset(f,p);
        quiet:Game_Actions; quiet.bandage=wanted.bandage; quiet.kit=wanted.kit;
        held:=f.holstered; f.holstered=true;
        fighter_actions(f,p,.{},quiet);
        f.holstered=held; p.held=0;
        return true;
    }
    // A shot samples the room around the shooter.
    if wanted.trigger && net_patch walk_visit(net_patch,p.x,p.z,p.ground);
    calm:=input; calm.jump=false; calm.prone=false; wanted.interact=false;
    pitch:=p.pitch; yaw:=p.yaw; drift:=f.drift;
    if fighter_actions(f,p,calm,wanted) {
        vehicle_fired=true;
        if f.slot==2 {
            // Shots from a seat keep the older pump kick, which settles.
            p.pitch=pitch; p.yaw=yaw; f.drift=drift;
            strength:=1-0.35*p.zoom; p.kick_pitch=0.047*strength;
            p.kick_yaw=0.00325*strength; if f.seed&1 p.kick_yaw= -p.kick_yaw;
        }
    }
    return true;
}
vehicle_checks :: ()->bool {
    if !vehicle_flat_check() { puts("Cruiser reference samples"); return false; }
    fleet_clear();
    c:=*net_vehicles[1]; c.id=1; vehicle_init(c); fleet_index(); vehicle_rides();
    defer { fleet_clear(); }
    m:Motion_Input; a:Vehicle_Action; p:Walker;
    p.x=c.x; p.z=c.z+3; p.ground=c.y;
    m.first_person=true;
    a.interact=true;
    // Facing the car, but over its roof and light bar.
    m.pitch=0.12;
    if vehicle_step(1,m,a,*p) return false;
    m.pitch= -0.5;
    if !vehicle_step(1,m,a,*p) || c.engine_off!=1 return false;
    q:Walker; q.x=c.x; q.z=c.z+3; q.ground=c.y;
    if !vehicle_step(2,m,a,*q) || vehicle_seat(2,c)!=2 return false;
    a.interact=false; a.seat=1;
    if !vehicle_step(2,m,a,*q) || vehicle_seat(2,c)!=2 return false;
    m.forward=1; a.siren=true; a.horn=true;
    if !vehicle_step(1,m,a,*p) || !c.siren || !c.horn || c.tank>=7500 return false;
    a.siren=false; a.engine=true;
    vehicle_step(1,m,a,*p); a.engine=false;
    vehicle_step(1,m,a,*p);
    if c.engine_off!=2 return false;
    m.forward=0; vehicle_step(1,m,a,*p);
    m.forward=1; vehicle_step(1,m,a,*p);
    if c.engine_off!=0 return false;
    a.interact=true;
    return vehicle_step(1,m,a,*p) && !vehicle_seat(1,c) && !vehicle_seated(1);
}

// Reference samples from game/vehicle.lua drive and advance on flat pavement
// with the bundled LuaJIT. Test boost, loaded steering, handbrake, coast, reverse.

vehicle_flat_check :: ()->bool {
    c:Vehicle_Frame; c.kind=1; c.occupants[0]=1; c.gear=1;
    car_flat=true; defer car_flat=false;
    for i:1..480 {
        m:Motion_Input;
        if i>180 && i<=290 m.side= -1;
        if i<=290 m.forward=1; else if i>390 m.forward= -1;
        m.sprint=i>140 && i<=250;
        vehicle_drive(*c,m,i>240 && i<=290);
        if i==60 && walk_abs(c.speed-8.034775)>0.001 return false;
        if i==180 && walk_abs(c.z-cast(float)34.607056)>0.001 return false;
        if i==240 && walk_abs(c.speed-25.31076)>0.001 return false;
        if i==300 && walk_abs(c.angle-cast(float)1.6157507)>0.001 return false;
        if i==360 && walk_abs(c.speed-cast(float)11.995704)>0.001 return false;
    }
    return walk_abs(c.x-46.16649)<0.001 && walk_abs(c.z-67.95187)<0.001 && walk_abs(c.speed+cast(float)5.7323565)<0.001;
}

