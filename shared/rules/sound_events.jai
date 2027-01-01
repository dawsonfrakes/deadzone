// Sounds that only the authority can place: other players' steps, bullet
// contacts, confirmed hits, vehicle crashes and finished treatments. The last
// NET_SOUNDS repeat in every snapshot, so a lost packet costs nothing. A join is
// silent. Everything here is shared, the mixer is in world_audio.jai.
SOUND_STEP :: 1;    // tag surface, flags cue from 0, 4 crouched, footwear from 8
SOUND_IMPACT :: 2;  // tag surface, flags 1 vehicle, 2 pellet, 4 heavy, 8 an arrow, 16 a can that keeps no mark. key is the prop's placement plus one
SOUND_HIT :: 3;     // tag Hit_Cue, owner the shooter, flags 8 an arrow, 16 a fist or a blade
SOUND_CRASH :: 4;   // tag 1 light, 2 medium, 3 heavy, 4 a body
SOUND_MEDICAL :: 5; // tag 1 cloth, 2 first aid
SOUND_CONTACT :: 6; // fists and blades. tag surface, 13 a vehicle, flags 2 a blade. Flags 1 a body, then tag is the strike, 4 unprotected, 8 its head
Sound_Event :: struct { x,y,z:float; tick:u32; kind,tag,flags,owner,victim:u8; normal:[3]s8; key:u32; }
net_sounds:[NET_SOUNDS]Sound_Event;
net_sound_count,net_sound_initial:u32;
sound_push :: (e:Sound_Event) {
    if on_server() {
        s:=*net_sounds[net_sound_count%net_sounds.count];
        s.*=e; s.tick=server_clock; net_sound_count+=1;
    }
}
sound_batch_valid :: (rows:[]Sound_Event,count:u32,initial:u32)->bool {
    if initial>count || count<net_sound_count return false;
    n:=cast(int)count; if n>rows.count n=rows.count;
    limits:=u8.[0,12,12,6,4,2,13];
    for i:0..n-1 {
        e:=*rows[i]; bits:=cast(*u32)e;
        for k:0..2 if (bits[k]&0x7f800000)==0x7f800000 return false;
        if !e.kind || e.kind>6 || !e.tag || e.tag>limits[e.kind] || e.flags>31 ||
           e.owner>NET_SLOTS || e.victim>NET_SLOTS || (e.kind==SOUND_CONTACT && (e.flags&1) && e.tag>12) return false;
    }
    return true;
}

// game/data/z2/surfaces.table order: concrete, grass, dirt, wood, metal, hollow,
// grate, chain, wire, water, shallow, carpet. town.surface at the feet. The
// walking patch already holds every nearby face with its material.
SURFACES :: 12;
surface_under :: (x:float64,ground_y:float64,z:float64)->int {
    w:=walk_world; tag:=1;
    if !w return tag;
    top:=ground_y+0.14; dy:float64= -0.49; limit:float64=1;
    for index:walk_run(w,x,z) {
        f:=*land_faces[index];
        if f.low>top || f.high<top+dy continue;
        ax:=cast(float64)f.a[0]; az:=cast(float64)f.a[2];
        bx:=f.b[0]-ax; bz:=f.b[2]-az; cx:=f.c[0]-ax; cz:=f.c[2]-az;
        px:=dy*cz; pz:= -dy*cx;
        det:=bx*px+bz*pz;
        if det<=0.000000000001 continue;
        sx:=x-ax; sz:=z-az;
        s:=sx*px+sz*pz; if s<0 continue;
        qy:=sz*bx-sx*bz; t:=dy*qy;
        if t<0 || s+t>det || !walk_solid(f) continue;
        ay:=cast(float64)f.a[1];
        sy:=top-ay; by:=f.b[1]-ay; cy:=f.c[1]-ay;
        k:=(cx*(sy*bz-sz*by)+cy*qy+cz*(sx*by-sy*bx))/det;
        if k<0 || k>=1 continue;
        // Water wins where a lake shares its plane with the terrain.
        id:=cast(int)face_surface(f); wet:=id==10 || id==11;
        if k<limit-0.0000001 || (k<=limit+0.0000001 && wet) { limit=k; tag=id; }
    }
    return tag;
}

// The same lookup along any segment and without a patch, for bullets on the
// authority and the tires of distant cars. It may load a collision cell.
Surface_Hit :: struct { tag:int=1; found:bool; t:float64=1; normal:V3; }
surface_try :: (h:*Surface_Hit,o:V3,d:V3,a:V3,b:V3,c:V3,tag:int) {
    ax:=cast(float64)a[0]; ay:=cast(float64)a[1]; az:=cast(float64)a[2];
    bx:=b[0]-ax; by:=b[1]-ay; bz:=b[2]-az; cx:=c[0]-ax; cy:=c[1]-ay; cz:=c[2]-az;
    px:=d[1]*cz-d[2]*cy; py:=d[2]*cx-d[0]*cz; pz:=d[0]*cy-d[1]*cx;
    det:=bx*px+by*py+bz*pz; if det<=0.000000000001 return;
    sx:=o[0]-ax; sy:=o[1]-ay; sz:=o[2]-az;
    u:=sx*px+sy*py+sz*pz; if u<0 || u>det return;
    qx:=sy*bz-sz*by; qy:=sz*bx-sx*bz; qz:=sx*by-sy*bx;
    v:=d[0]*qx+d[1]*qy+d[2]*qz; if v<0 || u+v>det return;
    t:=(cx*qx+cy*qy+cz*qz)/det; if t<0 || t>=1 return;
    wet:=tag==10 || tag==11;
    if t>=h.t-0.0000001 && !(t<=h.t+0.0000001 && wet) return;
    h.found=true; h.t=t; h.tag=tag;
    x:=by*cz-bz*cy; y:=bz*cx-bx*cz; z:=bx*cy-by*cx; n:=sqrt_fn(x*x+y*y+z*z);
    h.normal=.[cast(float)(x/n),cast(float)(y/n),cast(float)(z/n)];
}
// The same for feet, bullets and hands
surface_ray :: (o:V3,d:V3,feet:bool=true)->Surface_Hit {
    h:Surface_Hit;
    w:=land_line(o,d);
    while land_next(*w,cast(float)h.t) for i:0..land_list_count-1 {
        f:=*land_faces[land_list[i]]; if f.owner && (cover_table.kind[f.owner-1]==2 || net_breaks[f.owner-1]) continue;
        surface_try(*h,o,d,f.a,f.b,f.c,cast(int)face_surface(f));
    }
    t,n:=land_ray(o,d,1); if cast(float64)t<h.t { h.found=true; h.t=t; h.normal=n; h.tag=land_surface(o[0]+d[0]*t,o[2]+d[2]*t); }
    t,n=tree_ray(o,d,1); if cast(float64)t<h.t { h.found=true; h.t=t; h.normal=n; h.tag=4; }
    if supply_count { t,n=supply_fraction(o,d); if cast(float64)t<h.t { h.found=true; h.t=t; h.normal=frag_unit(n); h.tag=5; } }
    return h;
}

// game/data/contacts.table. Aimed walk plants by weapon family, stance and
// heading, in ticks of the shared 60 tick stride.
step_contacts:[10][8][2]u8=.[
    .[.[4,32],.[16,48],.[16,46],.[4,34],.[4,30],.[4,32],.[16,48],.[16,48]], // ar, ak
    .[.[8,42],.[14,46],.[20,50],.[4,40],.[8,42],.[10,44],.[14,46],.[14,46]], // low
    .[.[4,32],.[16,48],.[16,46],.[4,34],.[4,30],.[4,32],.[16,48],.[16,48]], // shotgun
    .[.[8,42],.[14,46],.[20,50],.[4,40],.[8,42],.[10,44],.[14,46],.[14,46]],
    .[.[4,32],.[20,48],.[14,44],.[14,42],.[4,32],.[4,32],.[20,48],.[20,48]], // magnum
    .[.[10,34],.[14,46],.[12,42],.[8,50],.[10,34],.[10,44],.[14,44],.[14,46]],
    .[.[4,32],.[16,48],.[16,46],.[4,38],.[4,30],.[4,32],.[16,48],.[16,48]], // hunt
    .[.[8,42],.[14,46],.[20,50],.[4,40],.[8,42],.[12,44],.[14,46],.[14,46]],
    .[.[5,35],.[18,50],.[16,46],.[5,36],.[5,35],.[5,35],.[18,50],.[18,50]], // bows
    .[.[9,34],.[15,46],.[16,46],.[6,42],.[6,32],.[4,41],.[14,46],.[15,46]]
];
// Item ids of game/arsenal.lua. Pistols have no recorded gait, use the magnum's.
step_family :: (slot:u32)->int {
    if slot==2 return 1;
    if slot==4 || (slot>=43 && slot<=45) return 2;
    if slot==5 return 3;
    if slot>=50 return 4;
    return 0;
}
// gait.direction for a moving walker: forward, back, left, right, then the
// diagonals nw, ne, sw, se. -1 is a sprint.
step_heading :: (side:float,forward:float)->int {
    if forward>5.4 return -1;
    x:=walk_abs(side); z:=walk_abs(forward);
    if x>z*0.41421356 && z>x*0.41421356 {
        i:=4; if forward<=0 i=6; if side>0 i+=1;
        return i;
    }
    if x>z { if side>0 return 3; return 2; }
    if forward<0 return 1;
    return 0;
}
// sound.track. Actual travel per tick, never input velocity alone. Run it once
// per tick after the move, outside replay.
STEP_WALK :: 1; STEP_RUN :: 2; STEP_JUMP :: 3; STEP_LAND :: 4;
STEP_BOOT :: 0; STEP_CONVEYS :: 1; STEP_STEALTH :: 2; STEP_BARE :: 3; // footwear, see step_levels.jai
Step_State :: struct {
    ready,air,using_kit:bool;
    life,delay,wrap,kits,heal:u32;
    x,z,step:float64;
}
// Returns a step cue and a finished treatment, zero for neither.
step_track :: (s:*Step_State,p:*Walker,f:*Fighter,seat:int)->int,int {
    wrap:u32; for i:0..3 if f.effects[i]>wrap wrap=f.effects[i];
    x:=cast(float64)p.x+p.dx_error; z:=cast(float64)p.z+p.dz_error;
    if !s.ready || s.life!=f.life || f.hp<=0 || seat==1 {
        s.*=.{true,p.y>0,f.using_kit,f.life,0,wrap,f.kits,f.heal_ticks,x,z,0.65};
        return 0,0;
    }
    medical:=0;
    if wrap>s.wrap medical=1;
    if s.using_kit && s.heal==1 && !f.heal_ticks && f.kits<s.kits medical=2;
    s.wrap=wrap; s.kits=f.kits; s.heal=f.heal_ticks; s.using_kit=f.using_kit;
    if seat { s.x=x; s.z=z; return 0,medical; }
    distance:=sqrt_fn((x-s.x)*(x-s.x)+(z-s.z)*(z-s.z));
    speed:=sqrt_fn(cast(float64)p.forward*p.forward+cast(float64)p.side*p.side);
    cue:=0;
    if s.delay s.delay-=1;
    if p.y>0 {
        if !s.air && p.vy>0 cue=STEP_JUMP;
        s.step=0;
    } else if s.air { cue=STEP_LAND; s.step=0; }
    else if speed<0.25 || p.prone s.step=0.65;
    else if !f.holstered && p.zoom>=0.95 && p.stride>0 && !f.reload_ticks {
        // Two contact schedules must not give two steps for one plant.
        way:=step_heading(p.side,p.forward);
        if way>=0 {
            row:=2*step_family(f.slot); if p.crouch>0.5 row+=1;
            pair:=step_contacts[row][way]; phase:=cast(u8)(p.stride%60);
            if (phase==pair[0] || phase==pair[1]) && distance>0 && distance<1.6 && !s.delay cue=STEP_WALK;
        }
        s.step=0;
    } else if distance<1.6 {
        length:float64=0.91; if speed>3 length=1.45; if speed>5.4 length=1.85;
        s.step+=distance/length;
        if s.step>=1 { s.step-=1; cue=STEP_WALK; if speed>3 cue=STEP_RUN; }
    }
    if cue s.delay=12;
    s.air=p.y>0; s.x=x; s.z=z;
    return cue,medical;
}
// The original has one footwear state for each kind of shoe. The boots and any
// shoe without a kind keep the loudest.
step_shoe :: (f:*Fighter)->int {
    if f.stash.feet==58 return STEP_CONVEYS;
    if f.stash.feet==59 return STEP_STEALTH;
    if !f.stash.feet return STEP_BARE;
    return STEP_BOOT;
}

server_steps:[NET_SLOTS]Step_State;
// Once per peer and tick, with that peer's walking patch selected.
sound_peer_tick :: (index:int,p:*Walker,f:*Fighter,seat:int) {
    cue,medical:=step_track(*server_steps[index],p,f,seat);
    if medical {
        y:=p.ground+p.y+1.2-0.45*p.crouch-0.9*p.flat;
        sound_push(.{p.x,y,p.z,0,SOUND_MEDICAL,cast(u8)medical,0,cast(u8)(index+1),0,.[0,0,0],0});
    }
    if !cue return;
    flags:=cast(u8)(cue-1);
    if p.crouch>0.5 flags|=4;
    flags|=cast(u8)(step_shoe(f)<<3);
    tag:=cast(u8)surface_under(cast(float64)p.x+p.dx_error,p.ground,cast(float64)p.z+p.dz_error);
    sound_push(.{p.x,p.ground+0.06,p.z,0,SOUND_STEP,tag,flags,cast(u8)(index+1),0,.[0,0,0],0});
}
// vehiclehealth.lua strengths by the speed lost to a wall, in m/s.
sound_crash :: (x:float,y:float,z:float,lost:float) {
    if lost<=4 return;
    tag:u8=3; if lost<18 tag=2; if lost<9 tag=1;
    sound_push(.{x,y+0.65,z,0,SOUND_CRASH,tag,0,0,0,.[0,0,0],0});
}
sound_run_over :: (p:*Walker) { sound_push(.{p.x,p.ground+p.y+1,p.z,0,SOUND_CRASH,4,0,0,0,.[0,0,0],0}); }
