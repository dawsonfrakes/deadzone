// Sights, kick and hip spread from game/rifle.lua and game/kick.lua.
SIGHT_RAD :: 0.017453292519943295;
sight_random :: (f:*Fighter)->float64 {
    f.seed=cast(u32)(cast(u64)f.seed*16807%2147483647);
    return cast(float64)f.seed/2147483647;
}
sight_rifle :: (item:u32)->bool { return item==1 || item==3; }
sight_recover :: (f:*Fighter,p:*Walker) {
    age:=cast(float64)f.since/60;
    if !sight_rifle(f.slot) {
        p.kick_pitch*=cast(float)0.8324895; // exp(-11/60)
        left:=0.26-age; if left<0 left=0;
        p.kick_yaw*=cast(float)(left/(left+1.0/60));
        return;
    }
    hold:=0.12; rate:=100*SIGHT_RAD; if f.slot==3 { hold=0.16; rate=200*SIGHT_RAD; if !p.first_person rate*=0.8; }
    rest:=age-hold; before:=rest-1.0/60;
    if before<0 before=0;
    size:=sqrt_fn(cast(float64)p.kick_pitch*p.kick_pitch+cast(float64)p.kick_yaw*p.kick_yaw);
    if rest>0.0000001 && size>0 {
        left:=1-0.5*rate*(rest*rest-before*before)/size; if left<0 left=0;
        p.kick_pitch=cast(float)(p.kick_pitch*left); p.kick_yaw=cast(float)(p.kick_yaw*left);
    }
}
sight_step :: (value:*float,up:bool,rise:float,fall:float) {
    if up value.*+=1/(60*rise); else value.*-=1/(60*fall);
    if value.*>0.999999 value.*=1;
    if value.*<0.000001 value.*=0;
}
// Move the sights and the hands by one tick.
// Hands, blades and grenades have no sights to raise.
sight_has :: (f:*Fighter)->bool { return f.glasses || (!f.holstered && !f.frag_equipped && !gun_blade(gun_number(f.slot))); }
GLASSES :: 18; // what Walker.held says of binoculars
sight_raise :: (f:*Fighter,p:*Walker,wanted:bool) {
    if f.glasses {
        // Both binocular definitions take 125 ms up and 150 ms down. The view changes once they are up.
        f.aim=wanted && !f.heal_ticks && !p.roll && !f.throw_tick && (walk_choices || p.stance_timer==0);
        sight_step(*f.arm,f.aim,0.125,0.150); p.zoom=0; if f.aim && f.arm>=1 p.zoom=1;
        return;
    }
    s:=gun_spec(f);
    f.aim=wanted && !f.reload_ticks && !f.holstered && (walk_choices || p.stance_timer==0) && !gun_blade(gun_number(f.slot));
    sight_step(*p.zoom,f.aim,s.aim_in,s.aim_out);
    sight_step(*f.arm,f.aim,s.arm_in,s.arm_out);
}
// The scope drifts along a slanted sine that turns the aim. Its clock runs
// only while aiming. Holding Sprint steadies it after 21 ticks and releasing
// it takes as long.
sight_sway :: (f:*Fighter,p:*Walker,sprint:bool) {
    if sprint && f.aim { if f.breath<21 f.breath+=1; else f.breath=21; }
    else if f.breath>=21 && f.breath<41 f.breath+=1;
    else f.breath=0;
    if f.slot!=5 || !f.aim return;
    before:=sin_fn(cast(float64)f.sway*6.283185307179586/420);
    f.sway=(f.sway+1)%420;
    step:=sin_fn(cast(float64)f.sway*6.283185307179586/420)-before;
    if p.prone step*=0.25; else if p.crouch>0.5 step*=0.5;
    if f.breath>=21 step*=0.1;
    side:=cast(float)(SIGHT_RAD*step);
    f.drift+=side; p.yaw+=side;
    p.pitch+=side*0.5;
    if p.pitch>1.40 p.pitch=1.40;
    if p.pitch< -1.34 p.pitch= -1.34;
}
// A pistol fired from the hip while prone climbs no further than this.
sight_limit :: (f:*Fighter,p:*Walker)->float {
    if p.prone && !f.holstered && gun_pistol(gun_number(f.slot)) && p.zoom==0 return 0.35;
    return 1.40;
}
// The launch line is fixed before the shot moves the gun.
Shot_Ray :: struct { yaw,pitch,zoom:float; hand,cam:V3; seed:u32; }
shot_ray:Shot_Ray;
sight_ray :: (f:*Fighter,p:*Walker)->Shot_Ray {
    r:Shot_Ray;
    r.yaw=p.yaw+p.kick_yaw; r.pitch=p.pitch+p.kick_pitch; r.zoom=p.zoom; r.seed=f.seed;
    bend:=walk_fold(p); reach:=1.5-0.56*p.crouch-1.2*p.flat; if bend.drop>0 reach=car_min(reach,1.5-bend.drop);
    r.hand=.[p.x+bend.x,p.ground+p.y+reach,p.z+bend.z];
    x,y,z:=walk_camera(p); r.cam=.[x,y,z];
    if f.slot==1 && p.first_person && p.zoom>0 {
        // January AR marks sit 6 to 7 cm below the sight line.
        drop:=0.065*p.zoom; sp:=cast(float)sin_fn(r.pitch);
        r.cam[0]-=drop*sp*cast(float)sin_fn(r.yaw);
        r.cam[1]-=drop*cast(float)cos_fn(r.pitch);
        r.cam[2]-=drop*sp*cast(float)cos_fn(r.yaw);
    }
    return r;
}
sight_fire :: (f:*Fighter,p:*Walker) {
    n:=gun_number(f.slot); s:=*gun_specs[n-1];
    cone:float64=0.5*cast(float64)s.scale+s.bloom; if p.y>0 && cone<3.5 cone=3.5;
    if n==GUN_SG cone=0; // the pump only spreads its pellets
    cone*=SIGHT_RAD*(1-cast(float64)p.zoom);
    shot_ray=sight_ray(f,p);
    f.since=0;
    if gun_bow(n) f.burst=2;
    else if !sight_rifle(f.slot) {
        // The others jump once and stay there. The next command carries it.
        rise:float=0.0125; if p.first_person rise=0.016;
        if n==GUN_HUNT rise+=(0.016-rise)*p.zoom;
        limit:=sight_limit(f,p);
        if p.pitch+rise>limit rise=limit-p.pitch;
        p.pitch+=rise; p.kick_pitch=0; p.kick_yaw=0;
        side:=0.1*SIGHT_RAD; if sight_random(f)<0.5 side= -side;
        f.drift+=cast(float)side; p.yaw+=cast(float)side;
    } else {
        // Each click picks a side. A held AK swings back across.
        held:=f.slot==3 && f.burst==2;
        sign:float64=1; if sight_random(f)<0.5 sign= -1;
        roll:=sight_random(f);
        if held && walk_abs(p.kick_yaw)>0.2*SIGHT_RAD { sign=1; if p.kick_yaw>0 sign= -1; }
        wide:=0.4; if f.slot==3 wide=0.1;
        p.kick_yaw+=cast(float)(sign*SIGHT_RAD*(0.4+wide*roll));
        if f.slot==3 {
            climb:=0.7; if held climb=1;
            if !p.first_person climb*=0.8;
            p.kick_pitch+=cast(float)(climb*SIGHT_RAD);
        }
        f.burst=2;
    }
    theta:=sight_random(f)*6.283185307179586; radius:=sqrt_fn(sight_random(f))*cone;
    shot_ray.yaw+=cast(float)(radius*cos_fn(theta)); shot_ray.pitch+=cast(float)(radius*sin_fn(theta));
    shot_ray.seed=f.seed;
}
PUNCH_SPEED :: 0.6;
sight_hold :: (f:*Fighter,p:*Walker)->Walk_Hold {
    h:Walk_Hold; h.recent=f.since<=19;
    if f.glasses { h.aiming=f.aim; h.zoom=p.zoom; h.speed=gun_specs[GUN_AR-1].speed; }
    // A swing plants the feet. The amount is a choice, no source gives one.
    if f.punch && walk_choices { h.recent=true; h.zoom=1; h.speed=PUNCH_SPEED; return h; }
    if f.holstered return h;
    h.aiming=f.aim; h.zoom=p.zoom; h.speed=gun_spec(f).speed;
    return h;
}
