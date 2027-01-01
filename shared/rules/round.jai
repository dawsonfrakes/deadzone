// Battle royale clock, gas, scores and canopy shared by the authority,
// prediction and presentation. Port of game/roundstate.lua.
ROUND_QUEUE :: 1; ROUND_FORT :: 2; ROUND_LIVE :: 3; ROUND_DONE :: 4;
ROUND_X :: 112.0; ROUND_Z :: -246.0;
county_place :: (x:float,z:float)->int { // one plus the number of the town around this point, 0 for none
    for k:0..town_count-1 { t:=*towns[k]; if t.r>0 && (t.x-x)*(t.x-x)+(t.z-z)*(t.z-z)<t.r*t.r return k+1; } return 0;
}
ROUND_GAS_LIMIT :: 180;
ROUND_RELEASE :: 950.0; ROUND_CLEARANCE :: 470.0;
ROUND_TAU :: 6.283185307179586;
// ar, shotgun, ak, magnum, hunt, punch, gas, bomb, world, as in br.causes.
CAUSE_PUNCH :: 6; CAUSE_GAS :: 7; CAUSE_BOMB :: 8; CAUSE_WORLD :: 9;
CAUSE_FRAG :: 18; CAUSE_FIRE :: 19; CAUSE_FUMES :: 20; CAUSE_VEHICLE :: 21; // 10 to 17 are the later weapons
FEED_AWARD :: 1; FEED_HEAD :: 2; // bits of award
Round_Feed :: struct { killer,victim,cause,award:u32;
    assist,share,look:u32; } // the weapon's finish, who else hurt the victim most, and their part of the damage in hundredths of a percent
// White, then blue, green, yellow, orange and purple, to call a teammate by.
TEAM_COLORS :: u32.[0xffffff,0x5ca8ff,0x2fd06b,0xf8e23a,0xff8a1f,0xb566f5];
team_color :: (color:u32)->u32 { list:=TEAM_COLORS; return list[ifx color<list.count then color else 0]; }
Round_Player :: struct {
    phase,chute,land,grace,gas,team:u32;
    glide_x,glide_z,heading,nose,turn,lift:float;
    place,kills,points,killer,reason:u32;
    killer_hp:float;
    team_place:u32;
    color:u32; // place in TEAM_COLORS, 0 without a team
}
Round_State :: struct {
    active,phase,size,initial,remain,seed:u32; // the seed travels only once the zone is public
    countdown:s32; // whole seconds before deployment, -1 while short of teams
    seconds:float; // since deployment
    feed_count:u32;
    feed:[16]Round_Feed;
    teams,winner:u32;
    supply_x,supply_y,supply_z:float; // the current delivery
    supply_tick:u32; // when its plane set out, 0 for none
    training:u32; // endless, without gas, places or an end
    loot:u32; // how this match's loot lies, 0 until it can be seen
    filled:u32; // few players: the first zone is closed from the drop on
}
Round_Zone :: struct {
    x,z,r,tx,tz,tr,left:float64;
    wave:int;
    known,waiting:bool; // known once the first safe zone is public
}
net_round:Round_State;
net_round_players:[NET_SLOTS]Round_Player; // by player id, on both sides
// End of wait, end of movement (seconds after deployment), radius.
round_waves:=[3]float64.[.[420,780,1850],.[900,960,1080],.[1140,1200,620],.[1380,1440,340],
    .[1620,1680,185],.[1800,1860,95],.[1980,2040,43],.[2160,2220,0]];
// With few players the gas already stands around the first zone at the drop. They
// get the five minutes that follow a reveal, then the ordinary waves from the second on.
ROUND_FILLED :: 600.0;
ROUND_CLOSED :: 780.0; // the end of the first wave
round_clock :: (r:*Round_State)->float64 { return cast(float64)r.seconds+ifx r.filled then ROUND_FILLED else 0; }
round_public_zone :: ()->Round_Zone { return round_zone(cast(float64)net_round.seconds,net_round.seed,net_round.filled!=0); }
round_zone :: (since:float64,seed:u32,filled:=false)->Round_Zone {
    o:Round_Zone; seconds:=since;
    if filled {
        seconds+=ROUND_FILLED;
        if seconds<ROUND_CLOSED { o=round_zone(ROUND_CLOSED,seed); o.left+=ROUND_CLOSED-seconds; return o; }
    }
    if seconds<120 { o.left=120-seconds; o.waiting=true; return o; }
    x:float64=ROUND_X; z:float64=ROUND_Z; r:float64=5850;
    n:=cast(int)seed*15485863%2147483647;
    bearing:=cast(float64)n/2147483647.0*ROUND_TAU;
    first:=2000*sqrt_fn(cast(float64)(n*48271%2147483647)/2147483647.0);
    for v:round_waves {
        i:=it_index;
        angle:=bearing+cast(float64)i*2.4;
        offset:=(r-v[2])*0.55; if !i offset=first;
        a:=x+offset*cos_fn(angle); b:=z+offset*sin_fn(angle);
        if seconds<v[1] || i==round_waves.count-1 {
            t:=(seconds-v[0])/(v[1]-v[0]); if t<0 t=0; if t>1 t=1;
            o.x=x+(a-x)*t; o.z=z+(b-z)*t; o.r=r+(v[2]-r)*t;
            o.tx=a; o.tz=b; o.tr=v[2]; o.wave=i+1; o.known=true;
            o.waiting=seconds<v[0]; if o.waiting o.left=v[0]-seconds;
            return o;
        }
        x=a; z=b; r=v[2];
    }
    return o;
}
round_exposed :: (g:*Round_Zone,x:float64,z:float64)->bool {
    if !g.known return false;
    dx:=x-g.x; dz:=z-g.z;
    return g.r==0 || dx*dx+dz*dz>g.r*g.r;
}
// One exposure second. Returns the loss and the new toxicity count.
round_gas :: (g:*Round_Zone,x:float64,z:float64,level:u32)->float64,u32 {
    if !round_exposed(g,x,z) return 0,level;
    n:=level+1; if n>ROUND_GAS_LIMIT n=ROUND_GAS_LIMIT;
    if g.r==0 return 100,n;
    rates:=float64.[0.9,1,1.2,1.5,2,2.7,4]; toxic:=float64.[1.3,1.6,1.8,2.3,3,4,6];
    stage:=g.wave-1; if stage<1 stage=1;
    if n==ROUND_GAS_LIMIT return toxic[stage-1],n;
    return rates[stage-1],n;
}
round_log :: (value:float64)->float64 {
    x:=value; k:float64;
    while x>1.5 { x*=0.5; k+=1; }
    while x<0.75 { x*=2; k-=1; }
    y:=(x-1)/(x+1); y2:=y*y; term:=y; sum:=y;
    for i:1..20 { term*=y2; sum+=term/cast(float64)(2*i+1); }
    return 2*sum+k*0.6931471805599453;
}
// Remaining, placement, reward for eliminating this rank.
round_ranks:=[3]float64.[.[1,205000,1000],.[2,176463,1000],.[4,156259,830],.[16,89669,738],.[17,87255,730],
    .[40,53127,634],.[58,38333,596],.[73,29175,573],.[81,25034,562],
    .[86,22649,556],.[87,22189,555],.[88,21734,554],.[98,17449,543],
    .[118,10069,525],.[121,9055,522],.[123,8417,520],.[142,2683,508],
    .[151,500,500],.[190,500,500]];
round_points :: (n:int,column:int,size:u32)->u32 {
    if n<=1 return cast(u32)round_ranks[0][column];
    last:=0;
    for i:1..round_ranks.count-1 {
        if i==2 && size!=5 continue; // measured in Fives only, which the owner replaced with Threes
        a:=round_ranks[last]; b:=round_ranks[i];
        if cast(float64)n<=b[0] {
            f:=round_log(cast(float64)n/a[0])/round_log(b[0]/a[0]);
            return cast(u32)(a[column]+f*(b[column]-a[column])+0.5);
        }
        last=i;
    }
    return 500;
}
round_score :: (n:int,size:u32)->u32 { return round_points(n,1,size); }
round_price :: (n:int,size:u32)->u32 { return round_points(n,2,size); }

// Canopy. Fitted in the reference to eight December 22 flights.
CHUTE_LIMIT :: 1.22;
CHUTE_DEEP :: 80; // extra depth below the patch, for roofs 60 m under a diver
round_terrain :: (x:float64,z:float64)->float64 {
    return walk_ground(cast(float)x,cast(float)z,0);
}
round_visit :: (x:float64,z:float64,altitude:float64) {
    walk_visit(net_patch,cast(float)x,cast(float)z,cast(float)altitude);
}
round_height :: (x:float64,z:float64,level:float64,reach:float64)->float64 {
    // Rays always stop 18 m down.
    h:=walk_mesh_height(x,z,level);
    if h==WALK_NONE || h<=level-reach return WALK_NONE;
    return h;
}
// staticworld.nearestWall reduced to its use in town.landing.
round_touching :: (x:float64,z:float64,low:float64,high:float64)->bool {
    for index:walk_run(walk_world,x,z) {
        f:=*land_faces[index];
        if (f.flags&(FACE_WALL|FACE_SHELL))!=FACE_WALL || f.high<=low || f.low>=high || walk_outside(f,x,z,WALK_RADIUS) || !walk_solid(f) continue;
        band:Walk_Clip=---;
        walk_band(f,low,high,*band);
        d:=walk_distance2(*band,x,z);
        if d<WALK_RADIUS*WALK_RADIUS return true;
    }
    return false;
}
// town.landing. A clear standing place under the canopy, or WALK_NONE.
round_landing :: (x:float64,z:float64,top:float64,falling:bool)->float64 {
    if x-112>8191.6 || x-112< -8191.6 || z+246>8191.6 || z+246< -8191.6 || supply_lid(x,z,WALK_RADIUS)!=WALK_NONE return WALK_NONE;
    h,n:=walk_ray(x,top,z,-1050);
    pane:=walk_roof(x,z,top,h); if pane!=h { h=pane; n=1; }
    surface:=h;
    if surface!=WALK_NONE && falling {
        state,tread:=walk_tread(x,z,x,z,surface,top,top);
        if state==1 surface=tread;
        if round_touching(x,z,surface+WALK_STEP,surface+1.8) return WALK_NONE;
    }
    if surface!=h { h=surface; n=1; }
    if h==WALK_NONE || (n<0.55 && n> -0.55) || walk_blocked(x,h,z,1.8).solid return WALK_NONE;
    car:=walk_car_top(x,z); if car!=WALK_NONE && car>h+0.35 return WALK_NONE;
    up:=walk_ray(x,h+0.45,z,h+1.85); if up!=WALK_NONE return WALK_NONE;
    roof:=walk_roof(x,z,h+1.85,h+0.45); if roof>h+0.45 return WALK_NONE;
    for i:0..walk_body_count-1 {
        q:=*walk_bodies[i]; dx:=x-q.x; dz:=z-q.z; dy:=h-q.low;
        if dx*dx+dz*dz<0.36 && dy<1.85 && dy> -1.85 return WALK_NONE;
    }
    for y:float64.[h+0.4,h+1.45] {
        r:float64=WALK_RADIUS;
        if walk_segment(.[x-r,y,z],.[2*r,0,0],true)<1 || walk_segment(.[x,y,z-r],.[0,0,2*r],true)<1 return WALK_NONE;
    }
    return h;
}
round_glide_clear :: (x:float64,z:float64,a:float64,b:float64,feet:float64)->bool {
    hit:=walk_wall(x,z,a,b,feet+WALK_STEP,feet+1.74);
    if hit || walk_blocked(a,feet,b,1.74).solid return false;
    edge:=walk_tread(x,z,a,b,feet+WALK_STEP,feet+WALK_STEP,feet+1.74);
    return edge!=2;
}
round_near :: (a:float64,b:float64,limit:float64)->bool { return a-b<limit && b-a<limit; }
// Returns true at touchdown or while no landing place exists.
round_glide_step :: (p:*Walker,c:*Round_Player,px:*float64,pz:*float64,dt:float64)->bool {
    x:=px.*+c.glide_x*dt; z:=pz.*+c.glide_z*dt;
    altitude:=cast(float64)p.ground+p.y+p.vy*dt;
    floor_y:float64=WALK_NONE;
    // No county building is 150 m tall. Skip all contacts above that.
    if p.y<150 {
        round_visit(x,z,altitude);
        floor_y=round_height(x,z,altitude+0.1,18);
        if floor_y!=WALK_NONE {
            tx:=x; tz:=z; x=px.*; z=pz.*;
            mx:=tx-x; mz:=tz-z;
            longest:=mx; if longest<0 longest= -longest;
            other:=mz; if other<0 other= -other;
            if other>longest longest=other;
            step:float64=WALK_RADIUS*0.5;
            n:=cast(int)(longest/step); if cast(float64)n*step<longest n+=1; if n<1 n=1;
            mx/=cast(float64)n; mz/=cast(float64)n;
            for 1..n {
                if !round_near(mx,0,0.0000001) && round_glide_clear(x,z,x+mx,z,altitude) x+=mx;
                if !round_near(mz,0,0.0000001) && round_glide_clear(x,z,x,z+mz,altitude) z+=mz;
            }
            if !round_near(x,tx,0.0000005) || !round_near(z,tz,0.0000005) floor_y=round_height(x,z,altitude+0.1,18);
            if floor_y!=WALK_NONE {
                state,tread:=walk_tread(x,z,x,z,floor_y,altitude+WALK_STEP,altitude+WALK_STEP);
                if state==1 floor_y=tread;
            }
        }
    }
    if (floor_y!=WALK_NONE && altitude-floor_y<0.38) || altitude<=cast(float64)p.ground+0.4 {
        round_visit(x,z,altitude);
        h:=round_landing(x,z,altitude+0.6,true);
        if h==WALK_NONE && (x!=px.* || z!=pz.*) {
            h=round_landing(px.*,pz.*,altitude+0.6,true);
            if h!=WALK_NONE { x=px.*; z=pz.*; }
        }
        if h==WALK_NONE for i:1..24 {
            a:=cast(float64)i*2.4; d:=cast(float64)i*0.24;
            u:=x+cos_fn(a)*d; v:=z+sin_fn(a)*d;
            h=round_landing(u,v,altitude+0.6,true);
            if h!=WALK_NONE { x=u; z=v; break; }
        }
        if h==WALK_NONE for i:1..8 {
            a:=cast(float64)(cast(int)c.chute*8+i)*2.4;
            d:=1+cast(float64)((cast(int)c.chute+i)%16)*0.65;
            u:=x+cos_fn(a)*d; v:=z+sin_fn(a)*d;
            h=round_landing(u,v,altitude+0.6,true);
            if h!=WALK_NONE { x=u; z=v; break; }
        }
        if h==WALK_NONE return true;
        if altitude<=h+0.38 {
            px.*=x; pz.*=z; p.ground=cast(float)h; p.y=0; p.vy=0;
            c.chute=0; c.land=24; c.grace=300; c.glide_x=0; c.glide_z=0;
            c.heading=p.yaw; c.nose=0; c.turn=0; c.lift=0;
            p.pitch=car_range(p.pitch,-0.22,0.22);
            return true;
        }
        floor_y=h;
    }
    px.*=x; pz.*=z;
    if floor_y!=WALK_NONE p.ground=cast(float)floor_y;
    p.y=cast(float)(altitude-p.ground); if p.y<0 p.y=0;
    return false;
}
round_steer :: (p:*Walker,c:*Round_Player,m:Motion_Input) {
    dt:float64=1.0/60;
    p.yaw=m.yaw; p.pitch=car_range(m.pitch,-1.34,1.40); p.first_person=m.first_person;
    px:=cast(float64)p.x+p.dx_error; pz:=cast(float64)p.z+p.dz_error;
    // Measure height from the surface under the canopy, not the release point.
    altitude:=cast(float64)p.ground+p.y;
    under:=round_terrain(px,pz);
    if altitude-under<150 {
        round_visit(px,pz,altitude);
        roof:=round_height(px,pz,altitude+0.1,60);
        if roof!=WALK_NONE under=roof;
    }
    if under<altitude { p.ground=cast(float)under; p.y=cast(float)(altitude-p.ground); }
    aim:=cast(float64)car_range(p.pitch,-CHUTE_LIMIT,CHUTE_LIMIT);
    if p.y<50 aim=0;
    turn:=cast(float64)p.yaw-c.heading;
    while turn>ROUND_TAU*0.5 turn-=ROUND_TAU;
    while turn< -ROUND_TAU*0.5 turn+=ROUND_TAU;
    lift:=aim-c.nose;
    e:=sqrt_fn(turn*turn+lift*lift); k:float64;
    if e>0 { k=1.9*e; if k>1 k=1; k/=e; }
    da:=turn*k-c.turn; db:=lift*k-c.lift;
    d:=sqrt_fn(da*da+db*db); k=0;
    if d>0 { k=0.96*dt/d; if k>1 k=1; }
    rate:=c.turn+da*k; climb:=c.lift+db*k;
    heading:=c.heading+rate*dt; nose:=c.nose+climb*dt;
    c.turn=cast(float)rate; c.lift=cast(float)climb; c.heading=cast(float)heading; c.nose=cast(float)nose;
    down:= -nose; tilt:=down; if tilt<0 tilt= -tilt;
    sink:=9.72+29.4*tilt;
    speed:= -cast(float64)p.vy; if c.chute==1 speed=0;
    if speed<sink { speed+=(9.8+10*tilt*tilt*tilt)*dt; if speed>sink speed=sink; }
    else speed+=(sink-speed)*25*dt;
    cs:=cos_fn(heading); sn:=sin_fn(heading); cd:=cos_fn(down); sd:=sin_fn(down);
    fade:=math_pow(2.718281828459045,-0.62*dt);
    v:=(-cast(float64)c.glide_x*sn-cast(float64)c.glide_z*cs+28*down*cd*dt)*fade;
    u:=(cast(float64)c.glide_x*cs-cast(float64)c.glide_z*sn)*fade;
    if m.forward!=0 {
        way:float64=1; if m.forward<0 way= -1;
        along:=way*(v*cd+speed*sd);
        step:=4.92-along; if step>24.6*dt step=24.6*dt; if step<0 step=0;
        step*=way; v+=step*cd; speed+=step*sd;
    }
    if m.side!=0 u=cast(float64)m.side*27.38;
    p.vy=cast(float)-speed;
    c.glide_x=cast(float)(u*cs-v*sn); c.glide_z=cast(float)(-u*sn-v*cs);
    span:=speed*dt/0.38; steps:=cast(int)span; if cast(float64)steps<span steps+=1; if steps<1 steps=1;
    for 1..steps if round_glide_step(p,c,*px,*pz,dt/cast(float64)steps) break;
    p.x=cast(float)px; p.dx_error=cast(float)(px-p.x);
    p.z=cast(float)pz; p.dz_error=cast(float)(pz-p.z);
    if c.chute c.chute+=1;
}
round_flying :: (id:u32)->bool {
    return net_round.active!=0 && id!=0 && net_round_players[id-1].chute!=0;
}
// Round rules ahead of the ordinary on-foot command, shared by the
// authority and prediction. Returns true when the command is complete.
round_command :: (id:u32,p:*Walker,f:*Fighter,m:*Motion_Input,a:*Game_Actions,v:*Vehicle_Action)->bool {
    if !net_round.active || !id return false;
    c:=*net_round_players[id-1];
    if c.phase==ROUND_QUEUE return true;
    if c.phase==ROUND_DONE {
        // Bodies and vehicles in motion settle without any new actions.
        yaw:=p.yaw; if !vehicle_seated(id) yaw-=f.drift;
        neutral:Motion_Input; neutral.yaw=yaw; neutral.pitch=p.pitch; neutral.first_person=p.first_person;
        m.*=neutral; a.*=.{}; v.*=.{};
    }
    if c.phase==ROUND_FORT a.equip_frag=false;
    if c.chute && f.hp>0 {
        round_steer(p,c,m.*);
        p.crouch=0; p.flat=0; p.side=0; p.forward=0;
        return true;
    }
    if c.land c.land-=1;
    return false;
}
round_valid :: (r:*Round_State,running:bool)->bool {
    if !r.active return true;
    if r.filled>1 || r.phase<ROUND_QUEUE || r.phase>ROUND_DONE || (r.size!=1 && r.size!=2 && r.size!=3) || r.remain>NET_SLOTS ||
       !(r.seconds>=0 && r.seconds<1000000) || (running && r.feed_count<net_round.feed_count) return false;
    for v:float.[r.supply_x,r.supply_y,r.supply_z] if !(v>-20000 && v<20000) return false;
    for f:r.feed if f.killer>NET_SLOTS || f.victim>NET_SLOTS || f.assist>NET_SLOTS || f.share>10000 || f.look>255 return false;
    return true;
}
