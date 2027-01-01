//
// Cars, what lies around, what flies, and the plane
//

car_models,wreck_models: [5] s16;
arrow_models: [3] s16;
glasses_model,plane_model,bomb_model,bullet_model,shell_model: s16;
part_models: [5][5] s16;
things_open :: () {
    names:=string.["","patrol","offroad","pickup","atv"];
    for i:1..4 { car_models[i]=body_named(tprint("car_%",names[i])); wreck_models[i]=body_named(tprint("wreck_%",names[i])); for k:0..4 part_models[i][k]=body_named(tprint("%_part_%",names[i],k+1)); }
    arrow_models[0]=body_named("arrow"); arrow_models[1]=body_named("arrow_explosive"); arrow_models[2]=body_named("arrow_fire");
    glasses_model=body_named("binoculars"); plane_model=body_named("plane"); bomb_model=body_named("bomb"); bullet_model=body_named("bullet_case"); shell_model=body_named("shell_case");
}
WRECK_TICKS :: 180; CAR_RANGE :: 650.0;
car_turn :: (c:*Vehicle_Frame)->Quat { return compose_q(axis_q(c.angle,1),compose_q(axis_q(-c.pitch,0),axis_q(c.roll,2))); }
// body, wheel_fl, wheel_fr, wheel_rl, wheel_rr, steering. The travel of the springs is left rear, left front, right rear, right front.
car_draw :: (c:*Vehicle_Frame) {
    dx:=c.x-camera.position.x; dz:=c.z-camera.position.z; d2:=dx*dx+dz*dz; if d2>CAR_RANGE*CAR_RANGE || (d2>40*40 && !seen_ball(c.x,c.z,6)) return;
    wreck:=c.damage>=100000; model:=ifx wreck then wreck_models[c.kind] else car_models[c.kind]; q:=car_turn(c); at:V3=.[c.x,c.y,c.z];
    tint:V3=.[1,1,1]; if !wreck { k:=clamp(1-cast(float)c.damage/160000,0.45,1); tint=.[k,k,k]; }
    b:=thing_add(model,at,q,ifx d2<110*110 then Body_Mode.NEAR else .FAR,tint); if b<0 return;
    travel:=int.[1,3,0,2];
    for w:0..3 { turn:=axis_q(c.spin,0); if w<2 turn=compose_q(axis_q(c.steer,1),turn); thing_bone(model,b,1+w,at,q,.[0,c.travel[travel[w]],0],turn); }
    thing_bone(model,b,5,at,q,.[0,0,0],axis_q(-c.steer*2.2,2));
}
cars_draw :: () {
    for i:0..fleet_count-1 { v:=*net_vehicles[fleet_ids[i]]; if v.kind && v.wreck_ticks<WRECK_TICKS car_draw(view_of(v)); }
}

// How each item lies on the ground: most stand as they were made, guns lie on their side.
item_lie :: (item:u32,yaw:float)->Quat { q:=axis_q(yaw,1); n:=gun_number(item); if n return compose_q(q,axis_q(1.570796,2)); return q; }
loot_draw :: (item:u32,x:float,y:float,z:float,yaw:float) {
    model:=item_models[min(item,59)]; m:=*body_models[model]; n:=gun_number(item); lift:=ifx n then m.high[0] else -m.low[1]; if item==SUPPLY_ITEM lift=0;
    dx:=x-camera.position.x; dz:=z-camera.position.z; thing_add(model,.[x,y+lift+0.004,z],item_lie(item,yaw),ifx dx*dx+dz*dz<20*20 then Body_Mode.NEAR else .FAR);
}
LOOT_FAR :: 48.0;
loot_all_draw :: () {
    e:=camera.position;
    for *d:net_drops { if !d.id || d.id==0xffffffff continue; dx:=d.x-e.x; dz:=d.z-e.z; item:=net_drop_items[it_index]; far:=ifx item==SUPPLY_ITEM then cast(float)500 else LOOT_FAR;
        if dx*dx+dz*dz<far*far && seen_ball(d.x,d.z,2) loot_draw(item,d.x,d.y,d.z,d.yaw); }
    if net_round.active && !net_round.loot return;
    n:=field_query(e.x,e.z,LOOT_FAR,field_draw.data,field_draw.count);
    for i:0..n-1 { k:=field_draw[i]; d:=*field_drops[k]; if seen_ball(d.x,d.z,1) loot_draw(field_items[k],d.x,d.y,d.z,d.yaw); }
}

// Thrown things between two states
frags_draw :: () {
    a,b,f:=view_pair(); if !b return;
    for i:0..cast(int)b.frag_count-1 {
        g:=b.frags[i]; if !g.serial || g.phase>1 continue; at:V3=.[g.x,g.y,g.z]; kind:=g.kind;
        for k:0..cast(int)a.frag_count-1 if a.frags[k].serial==g.serial { o:=*a.frags[k]; at=v_mix(.[o.x,o.y,o.z],at,f); break; }
        spin:=cast(float)(g.spin%628)/100+cast(float)view_past*0.13*ifx abs(g.vx)+abs(g.vz)>0.3 then 1.0 else 0.0;
        thing_add(item_models[16+min(kind,3)],at,compose_q(axis_q(spin,1),axis_q(spin*1.7,0)),.NEAR);
    }
}
round_at_age :: (r:*Round_Row,ticks:float)->V3,V3 {
    p:V3=.[r.x,r.y,r.z]; v:V3=.[r.vx,r.vy,r.vz]; whole:=cast(int)ticks;
    for 1..whole { d:=flight_step(r.weapon,*v); for *x:p x.*+=d[it_index]; }
    w:=v; d:=flight_step(r.weapon,*w); part:=ticks-cast(float)whole; for *x:p x.*+=d[it_index]*part;
    return p,v;
}
// How long ago a round left, in ticks of the picture, or -1 when it is not in the air
round_age :: (r:*Round_Row,tail:float)->float {
    if !r.weapon return -1;
    age:=view_past-cast(float64)r.tick; end:float64=600; if r.stop!=ROUND_FLYING end=cast(float64)r.stop/64;
    if age<0 || age>=end+tail || end<0.02 return -1;
    return cast(float)age;
}
arrows_draw :: () {
    for *r:net_rounds {
        if !r.arrow continue; age:=round_age(r,0); if age<0 continue;
        p,v:=round_at_age(r,age); yaw:=atan2(v[0],v[2]); tip:=atan2(v[1],sqrt(v[0]*v[0]+v[2]*v[2]));
        thing_add(arrow_models[clamp(cast(int)r.arrow-1,0,2)],p,compose_q(axis_q(yaw,1),axis_q(-tip,0)),.NEAR);
    }
}

// The plane with the supplies, the crate under its canopy and the falling bombs
supply_age :: ()->float64 {
    r:=*net_round; if !r.active || !r.supply_tick return -1;
    age:=view_past-cast(float64)r.supply_tick; if age<0 || age>SUPPLY_OVER return -1;
    return age;
}
supply_draw :: () {
    age:=supply_age(); if age<0 return; still:=axis_q(0,1); x:=net_round.supply_x; y:=net_round.supply_y; z:=net_round.supply_z;
    flying,height,along:=supply_plane(age); flying_on,height_on,after:=supply_plane(age+1);
    if flying thing_add(plane_model,.[x,y+height,z+along],axis_q(ifx after>=along then cast(float)0 else 3.141593,1),.FAR);
    if age>=SUPPLY_APPROACH && age<SUPPLY_TOUCH { h:=y+205*cast(float)((SUPPLY_TOUCH-age)/SUPPLY_DESCENT); thing_add(item_models[SUPPLY_ITEM],.[x,h,z],still,.NEAR); chute_draw(.[x,h-0.6,z],still,400+fmod(cast(float)age,192),.NEAR); }
    for i:0..SUPPLY_BOMBS-1 {
        left:=cast(float)((cast(float64)supply_impact(i)-age)/60); if left<=0 || left>6 continue;
        u,v:=supply_bomb(i); thing_add(bomb_model,.[x+u,y+180-5*(6-left)*(6-left),z+v*(left/6)*(left/6)],axis_q(1.3,0),.FAR);
    }
}
