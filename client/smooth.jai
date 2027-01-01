//
// The simulation runs at 60 Hz, pictures come at any rate, and news of the others with delays. Nothing here feeds back
// into prediction or the authority.
//
// view_tick is a steady estimate of the server's clock. Other players, cars and live grenades are drawn VIEW_DELAY ticks
// behind it, between two known states, so a bounce is never guessed.
//

VIEW_DELAY :: 4.0;
View_State :: struct { tick:u32; mask:Net_Set; lives:[NET_SLOTS]u32; players:[NET_SLOTS]Walker; acts:[NET_SLOTS]Act; fleet:Car_Batch; frags:[64]Frag_State; frag_count:u32; }
view_states: [8] View_State; view_first,view_count:int;        // a ring
view_tick,view_past: float64;
view_session: u32;
view_cars:   [NET_CARS] Vehicle_Frame; view_car_count:int;     // every touched car as it is drawn
view_car:    Vehicle_Frame;
view_self,view_before: Walker;
view_car_before: Vehicle_Frame;
act_before:  Act;
view_part:   float;                    // 0 to 1 between the last two own ticks
view_state :: (i:int)->*View_State { return *view_states[(view_first+i)%8]; }

view_mix :: (a:float,b:float,f:float)->float { return a+(b-a)*f; }
view_turn :: (a:float,b:float,f:float)->float {
    d:=b-a; while d>3.141593 d-=6.283185; while d< -3.141593 d+=6.283185;
    return a+d*f;
}
// Getting up and lying down play a clip by stance_timer. Run it to the drawn moment, also when it began or ended between the two states.
view_stance :: (p:*Walker,a:*Walker,b:*Walker,f:float,ticks:float) {
    if b.stance_timer>0 {
        left:=b.stance_timer+(1-f)*ticks/60; if left<=0.54 { p.stance_timer=left; return; }
        p.prone=a.prone; p.stance_low=a.stance_low; p.stance_timer=0; // not begun yet
        if a.stance_timer>0 { left=a.stance_timer-f*ticks/60; if left>0 p.stance_timer=left; }
    } else if a.stance_timer>0 {
        left:=a.stance_timer-f*ticks/60; if left<=0 return;
        p.prone=a.prone; p.stance_low=a.stance_low; p.stance_timer=left;
    }
}
view_walker :: (a:*Walker,b:*Walker,f:float,ticks:float=1)->Walker {
    p:=b.*; dx:=b.x-a.x; dy:=b.ground+b.y-a.ground-a.y; dz:=b.z-a.z;
    if dx*dx+dy*dy+dz*dz>16 return p; // a respawn or a seat
    p.x=view_mix(a.x,b.x,f); p.z=view_mix(a.z,b.z,f);
    feet:=view_mix(a.ground+a.y,b.ground+b.y,f); // the floor under them can change by a storey in a tick
    p.y=view_mix(a.y,b.y,f); p.ground=feet-p.y;
    p.yaw=view_turn(a.yaw,b.yaw,f); p.pitch=view_mix(a.pitch,b.pitch,f);
    p.crouch=view_mix(a.crouch,b.crouch,f); p.flat=view_mix(a.flat,b.flat,f); p.zoom=view_mix(a.zoom,b.zoom,f);
    p.side=view_mix(a.side,b.side,f); p.forward=view_mix(a.forward,b.forward,f);
    // A fresh kick starts at once and only its return is blended.
    if walk_abs(b.kick_yaw)<=walk_abs(a.kick_yaw) p.kick_yaw=view_mix(a.kick_yaw,b.kick_yaw,f);
    if b.kick_pitch<=a.kick_pitch p.kick_pitch=view_mix(a.kick_pitch,b.kick_pitch,f);
    if b.jump_tick>a.jump_tick && a.jump_tick>0 p.jump_tick=view_mix(a.jump_tick,b.jump_tick,f);
    view_stance(*p,a,b,f,ticks);
    return p;
}
view_vehicle :: (a:*Vehicle_Frame,b:*Vehicle_Frame,f:float)->Vehicle_Frame {
    c:=b.*; dx:=b.x-a.x; dy:=b.y-a.y; dz:=b.z-a.z;
    if a.id!=b.id || a.kind!=b.kind || dx*dx+dy*dy+dz*dz>64 return c;
    c.x=view_mix(a.x,b.x,f); c.y=view_mix(a.y,b.y,f); c.z=view_mix(a.z,b.z,f);
    c.angle=view_turn(a.angle,b.angle,f); c.pitch=view_turn(a.pitch,b.pitch,f); c.roll=view_turn(a.roll,b.roll,f);
    c.steer=view_mix(a.steer,b.steer,f); c.spin=view_turn(a.spin,b.spin,f);
    for i:0..3 c.travel[i]=view_mix(a.travel[i],b.travel[i],f);
    c.speed=view_mix(a.speed,b.speed,f); c.rpm=view_mix(a.rpm,b.rpm,f); c.throttle=view_mix(a.throttle,b.throttle,f);
    return c;
}
// This player drives the car, rides it with nobody at the wheel, or bailed from it. Prediction owns its pose.
view_local :: (v:*Vehicle_Frame)->bool {
    if net_watch return false; seat:=vehicle_seat(net_id,v);
    return seat==1 || (!v.occupants[0] && (seat || cast(u32)v.bailed==net_id));
}
view_find :: (b:*Car_Batch,id:u16)->*Vehicle_Frame { for i:0..cast(int)b.count-1 if b.cars[i].id==id return *b.cars[i]; return null; }
view_fleet :: () {
    view_car_count=0; a,b,f:=view_pair();
    for i:0..cast(int)net_cars_authority.count-1 {
        v:=*net_vehicles[net_cars_authority.cars[i].id]; if !v.kind continue;
        out:=*view_cars[view_car_count]; view_car_count+=1; out.*=v.*;
        if v==net_vehicle && view_local(v) { out.*=view_vehicle(*view_car_before,v,view_part); continue; }
        if !b continue; to:=view_find(*b.fleet,v.id); if !to continue;
        from:=view_find(*a.fleet,v.id); out.*=to.*; if from out.*=view_vehicle(from,to,f);
        out.damage=v.damage; out.wreck_ticks=v.wreck_ticks; out.occupants=v.occupants; // facts, not motion
    }
}
view_of :: (v:*Vehicle_Frame)->*Vehicle_Frame { for i:0..view_car_count-1 if view_cars[i].id==v.id return *view_cars[i]; return v; }
// Once for each picture
view_advance :: () {
    view_part=clamp(part_of_tick,0,1);
    if view_session!=news_serial { view_session=news_serial; view_count=0; view_before=net_player; view_car_before=net_vehicle.*; }
    view_tick+=cast(float64)min(delta,0.25)*60;
    if !view_count || view_state(view_count-1).tick!=net_received_tick {
        error:=cast(float64)net_received_tick-view_tick;
        if !view_count || error>9 || error< -9 view_tick=cast(float64)net_received_tick; else view_tick+=error*0.1;
        view_keep();
    }
    view_past=view_tick-VIEW_DELAY; seat:=vehicle_seat(net_id,net_vehicle);
    view_fleet(); view_car=view_of(net_vehicle).*;
    if net_watch { if net_id view_self=view_mixed(cast(int)net_id-1,*net_player,net_combat.life); return; }
    view_self=view_walker(*view_before,*net_player,view_part);
    if seat { // sit in the drawn car, not in the one the simulation has reached
        x,y,z:=vehicle_socket(*view_car,seat); view_self.x=x; view_self.y=0; view_self.ground=y-0.015; view_self.z=z;
    } else if net_combat.hp>0 && !net_match.finished && !(net_round.active && net_round.phase==ROUND_DONE) {
        view_self.yaw=wish.yaw+net_combat.drift; view_self.pitch=wish.pitch; // the mouse turns the picture at once. Only the feet wait for a tick
    }
}
view_keep :: () {
    if view_count==view_states.count { view_first=(view_first+1)%8; view_count-=1; }
    s:=view_state(view_count); view_count+=1;
    s.tick=net_received_tick; s.mask=.{}; s.fleet=net_cars_authority; s.frags=net_fragments; s.frag_count=net_frag_count;
    for i:0..net_remote_count-1 { k:=net_remote_ids[i]-1; set_add(*s.mask,cast(int)k); s.players[k]=net_remotes[i]; s.lives[k]=net_remote_combat[i].life; s.acts[k]=act_of(*net_remote_combat[i],net_remote_ids[i]); }
    if net_watch && net_id { set_add(*s.mask,cast(int)net_id-1); s.players[net_id-1]=net_player; s.lives[net_id-1]=net_combat.life; s.acts[net_id-1]=act_of(*net_combat,net_id); }
}
view_pair :: ()->*View_State,*View_State,float {
    if !view_count return null,null,0;
    i:=view_count-1; while i>0 && cast(float64)view_state(i-1).tick>=view_past i-=1;
    b:=view_state(i); if !i return b,b,0;
    a:=view_state(i-1); return a,b,clamp(cast(float)((view_past-cast(float64)a.tick)/cast(float64)(b.tick-a.tick)),0,1);
}
view_act :: (id:u32,f:*Fighter)->Act {
    a,b,t:=view_pair(); k:=cast(int)id-1;
    if !a || !set_has(*a.mask,k) || !set_has(*b.mask,k) return act_of(f,id);
    return act_mix(*a.acts[k],*b.acts[k],t);
}
view_remote :: (i:int)->Walker { return view_mixed(cast(int)net_remote_ids[i]-1,*net_remotes[i],net_remote_combat[i].life); }
view_mixed :: (k:int,latest:*Walker,life:u32)->Walker {
    a,b,f:=view_pair();
    if !a || !set_has(*a.mask,k) || !set_has(*b.mask,k) || a.lives[k]!=b.lives[k] || b.lives[k]!=life return latest.*;
    p:=view_walker(*a.players[k],*b.players[k],f,cast(float)(b.tick-a.tick));
    car,seat:=vehicle_ride(cast(u32)k+1);
    if seat { x,y,z:=vehicle_socket(view_of(car),seat); p.x=x; p.y=0; p.ground=y-0.015; p.z=z; }
    return p;
}

// The feet follow the ground exactly, so every bend of a hill used to jolt the camera. It keeps its pace over a bend and
// settles in about a fifth of a second, seldom off its place by more than 9 cm. Aiming takes it away.
VIEW_SPRING :: 12.0; VIEW_SWAY :: 0.2;
View_Ease :: struct { height,rise,off,pace:float; live:bool; }
view_eased: View_Ease;
view_ease :: (e:*View_Ease,p:*Walker,dt:float,on:bool)->float {
    if dt<=0 return e.off*(1-p.zoom);
    rise:=(p.ground-e.height)/dt; e.height=p.ground;
    if !on || p.y>0 || dt>0.1 || rise>22 || rise< -22 { if !on || dt>0.1 { e.off=0; e.pace=0; } e.live=false; }
    else { if e.live e.pace-=rise-e.rise; e.live=true; e.rise=rise; }
    k:=e.pace+VIEW_SPRING*e.off; u:=VIEW_SPRING*dt; f:=1/(1+u+0.48*u*u+0.235*u*u*u);
    e.off=(e.off+k*dt)*f; e.pace=(e.pace-VIEW_SPRING*k*dt)*f;
    if e.off>VIEW_SWAY { e.off=VIEW_SWAY; if e.pace>0 e.pace=0; } if e.off< -VIEW_SWAY { e.off= -VIEW_SWAY; if e.pace<0 e.pace=0; }
    return e.off*(1-p.zoom);
}
