//
// People: what each of them does just now, and where that puts their joints
//
// The server tests bullets against this, and the client draws it, out of the same clips. .pack/bake_people.py writes down
// where the joints are in each clip, 30 times a second. The legs and the upper half of a body have clips of their own, so
// one can reload while walking, and the upper half leans to where somebody looks.
//

Act :: struct { // what a pose needs besides the Walker, at one moment
    alive,aiming,aimed_shot,loaded,reloading,throwing,ready_throw,glasses:bool;
    gun,life,stage,strike,throw_kind,heal,seat,car,land:u32; // gun 0 is empty hands
    fast:bool;
    emote:s32;
    arm,since,reload,punch,throw_tick,emote_tick,cough,cough_left,inspect,heal_tick,dead,chute:float; // ticks, one-based where the source is
    chute_facing,chute_nose:float; // where the canopy points and its pitch. The view can be ahead of it
    reload_length,shots:u32;
}
HEAL_TICKS : [4]u32=.[0,180,300,60];
act_of :: (f:*Fighter,id:u32)->Act {
    a:Act; a.alive=f.hp>0; a.life=f.life; a.dead=cast(float)f.dead_ticks; if !a.alive return a;
    if !f.holstered a.gun=gun_number(f.slot);
    a.glasses=f.glasses; if a.glasses a.gun=0;
    a.aiming=f.aim; a.arm=f.arm; a.since=cast(float)f.since; a.aimed_shot=f.aimed_shot; a.shots=f.shots;
    if a.gun {
        a.loaded=f.magazine[a.gun-1]>0;
        if f.reload_ticks { a.reloading=true; a.stage=f.reload_stage; a.reload_length=gun_reload_length(f); a.reload=cast(float)(a.reload_length-f.reload_ticks); }
    }
    if f.punch { a.strike=f.strike; a.punch=cast(float)(STRIKES[f.strike-1].duration-f.punch); }
    a.throw_kind=f.throw_kind; a.throw_tick=cast(float)f.throw_tick; a.throwing=f.throw_tick!=0;
    a.ready_throw=f.frag_equipped && !a.throwing && !f.heal_ticks && !f.emote;
    a.emote=f.emote; a.emote_tick=cast(float)f.emote_tick;
    a.cough_left=cast(float)f.cough; a.cough=cast(float)f.cough_time; a.inspect=cast(float)f.inspect;
    if f.heal_ticks { a.heal=1; if f.using_kit a.heal=2; if f.using_gel a.heal=3; a.heal_tick=cast(float)(HEAL_TICKS[a.heal]-f.heal_ticks); }
    c,seat:=vehicle_ride(id); a.seat=cast(u32)seat; if seat { a.car=cast(u32)c.kind; a.fast=walk_abs(c.speed)>10; }
    if net_round.active && id { r:=*net_round_players[id-1]; a.chute=cast(float)r.chute; a.chute_facing=r.heading; a.chute_nose=r.nose; a.land=r.land; }
    return a;
}
// Between two known moments a clock runs only while it is the same action.
act_mix :: (a:*Act,b:*Act,f:float)->Act {
    r:=b.*;
    if a.life!=b.life || a.alive!=b.alive || f>=1 { if a.alive==b.alive || f>=1 return r; }
    run :: (a:float,b:float,f:float)->float { if a>0 && b>a return a+(b-a)*f; return b; }
    if a.alive && !b.alive return a.*; // the fall begins with its own snapshot
    if a.gun==b.gun {
        r.arm=a.arm+(b.arm-a.arm)*f; 
        if b.since>=a.since r.since=a.since+(b.since-a.since)*f;
        if a.reloading && b.reloading && a.stage==b.stage && b.reload>=a.reload r.reload=a.reload+(b.reload-a.reload)*f;
    }
    if a.strike==b.strike r.punch=run(a.punch,b.punch,f);
    if a.throw_kind==b.throw_kind r.throw_tick=run(a.throw_tick,b.throw_tick,f);
    if a.emote==b.emote r.emote_tick=run(a.emote_tick,b.emote_tick,f);
    r.cough=run(a.cough,b.cough,f); if r.cough<b.cough r.cough_left=b.cough_left+b.cough-r.cough;
    r.inspect=run(a.inspect,b.inspect,f); if a.heal==b.heal r.heal_tick=run(a.heal_tick,b.heal_tick,f);
    r.dead=run(a.dead,b.dead,f); r.chute=run(a.chute,b.chute,f);
    return r;
}

axis_q :: (angle:float,axis:int)->Quat { q:Quat; q[axis]=sin(angle*0.5); q[3]=cos(angle*0.5); return q; }
compose_q :: (a:Quat,b:Quat)->Quat {
    q:Quat;
    for i:0..2 {
        j:=(i+1)%3; k:=(i+2)%3;
        q[i]=a[3]*b[i]+a[i]*b[3]+a[j]*b[k]-a[k]*b[j];
    }
    q[3]=a[3]*b[3]-a[0]*b[0]-a[1]*b[1]-a[2]*b[2];
    return q;
}
rot :: (q:Quat,v:V3)->V3 {
    x:=2*(q[1]*v[2]-q[2]*v[1]); y:=2*(q[2]*v[0]-q[0]*v[2]); z:=2*(q[0]*v[1]-q[1]*v[0]);
    return .[v[0]+q[3]*x+q[1]*z-q[2]*y,v[1]+q[3]*y+q[2]*x-q[0]*z,v[2]+q[3]*z+q[0]*y-q[1]*x];
}
q_near :: (a:Quat,b:Quat,f:float)->Quat {
    s:float=1; if a[0]*b[0]+a[1]*b[1]+a[2]*b[2]+a[3]*b[3]<0 s=-1;
    q:Quat; n:float; for i:0..3 { q[i]=a[i]+(b[i]*s-a[i])*f; n+=q[i]*q[i]; }
    n=1/sqrt(max(n,0.000001)); for *q it.*=it.**n; return q;
}
v_add :: (a:V3,b:V3,s:float=1)->V3 { return .[a[0]+b[0]*s,a[1]+b[1]*s,a[2]+b[2]*s]; }
v_dot :: (a:V3,b:V3)->float { return a[0]*b[0]+a[1]*b[1]+a[2]*b[2]; }
v_len :: (a:V3)->float { return cast(float)sqrt_fn(v_dot(a,a)); }
v_mix :: (a:V3,b:V3,f:float)->V3 { return .[a[0]+(b[0]-a[0])*f,a[1]+(b[1]-a[1])*f,a[2]+(b[2]-a[2])*f]; }
v_unit :: (a:V3)->V3 { n:=v_len(a); if n<0.000000001 return .[0,0,1]; return .[a[0]/n,a[1]/n,a[2]/n]; }

//
// The clips
//

J_HIPS :: 0; J_SPINE :: 1; J_CHEST :: 2; J_NECK :: 3; J_HEAD :: 4;
J_UPPER_L :: 5; J_LOWER_L :: 6; J_HAND_L :: 7; J_GRIP_L :: 8; J_THIGH_L :: 9; J_SHIN_L :: 10; J_FOOT_L :: 11; J_TOE_L :: 12;
J_UPPER_R :: 13; J_LOWER_R :: 14; J_HAND_R :: 15; J_GRIP_R :: 16; J_THIGH_R :: 17; J_SHIN_R :: 18; J_FOOT_R :: 19; J_TOE_R :: 20;
J_KNEE_L :: 47; J_KNEE_R :: 50;    // the last six keep wrists, elbows and knees round when they bend
JOINTS :: 21;          // that the rules look at
BONES  :: 51;          // and with fingers and all else that holds skin
ARM_BONES :: 35;       // grip_r, grip_l and the rest of them

Clip  :: struct { name:[24]u8; first,frames:s32; seconds:float; }
Pose_Joint :: struct { at:V3; q:Quat; }
People_Head :: struct { magic:u32; clips,frames,joints,arm_clips,arm_frames,arm_joints:s32; }
CLIP_RATE :: 30.0;
clips:     [192] Clip;            // of whole people, and then of the arms
clip_count,arm_clip_first,arm_clip_count: int;
clip_joints: [4800*BONES] Pose_Joint;
arm_joints:  [2600*ARM_BONES] Pose_Joint;

// A family of clips is for what is in the hands.
FAMILY_LONG :: 0; FAMILY_PISTOL :: 1; FAMILY_EMPTY :: 2;
Gait :: enum { STAND; AIM; SPRINT; CROUCH; PRONE; CRAWL; JUMP; FALL; LAND; WALK_F; WALK_B; WALK_L; WALK_R; RUN_F; RUN_B; RUN_L; RUN_R; LOW_F; LOW_B; LOW_L; LOW_R; }
GAITS :: 21;
GAIT_NAMES :: string.["stand_%","aim_%","sprint_%","crouch_%","prone_%","crawl_%","jump_%","fall_%","land_%","walk_%_f","walk_%_b","walk_%_l","walk_%_r",
    "run_%_f","run_%_b","run_%_l","run_%_r","crouch_walk_%_f","crouch_walk_%_b","crouch_walk_%_l","crouch_walk_%_r"];
gait_clips: [3][GAITS] s16;

Deed :: enum { ROLL_L; ROLL_R; DOWN; UP; RELOAD_RIFLE; RELOAD_RIFLE_EMPTY; RELOAD_HEAVY; RELOAD_HEAVY_EMPTY; RELOAD_PISTOL; RELOAD_PISTOL_EMPTY; RELOAD_BOLT; RELOAD_BOLT_EMPTY;
    SHELL_IN; SHELL_CLOSE; BOLT; PUMP; BOW_DRAW; BOW_LOOSE; PUNCH_L; PUNCH_R; SLASH; THROW; BANDAGE; MEDKIT; DRAW; DRIVE; RIDE; RIDE_AIM; ATV; CHUTE; SEARCH; HIT; DIE_F; DIE_B; DIE_L;
    COUGH; WAVE; SIT; DANCE_1; DANCE_2; }
DEEDS :: 40;
DEED_NAMES :: string.["roll_l","roll_r","stand_to_prone","prone_to_stand","reload_rifle","reload_rifle_empty","reload_heavy","reload_heavy_empty","reload_pistol","reload_pistol_empty","reload_bolt","reload_bolt_empty",
    "shell_in","shell_close","bolt","pump","bow_draw","bow_loose","punch_l","punch_r","slash","throw","bandage","medkit","draw","drive","ride","ride_aim","atv","chute","search","hit","die_f","die_b","die_l",
    "cough","wave","sit","dance_1","dance_2"];
deed_clips: [DEEDS] s16;

clip_find :: (name:string,first:int,count:int)->s16 {
    for i:first..first+count-1 if text_of(clips[i].name)==name return cast(s16)i;
    print("There is no clip named %\n",name); return cast(s16)first;
}
text_of :: (name:[]u8)->string { s:string; s.data=name.data; while s.count<name.count && name[s.count] s.count+=1; return s; }
people_open :: ()->bool {
    if clip_count return true;
    file:=find_file("people"); h:People_Head; at:=size_of(People_Head);
    if !file || !read_file(file,*h,at) || h.magic!=0x504f5345 || h.joints!=BONES || h.arm_joints!=ARM_BONES || h.clips+h.arm_clips>clips.count || h.frames*BONES>clip_joints.count || h.arm_frames*ARM_BONES>arm_joints.count { print("people.bin is missing\n"); return false; }
    n:=(h.clips+h.arm_clips)*size_of(Clip); if !read_file(file,clips.data,n,at) return false; at+=n;
    n=h.frames*BONES*size_of(Pose_Joint); if !read_file(file,clip_joints.data,n,at) return false; at+=n;
    if !read_file(file,arm_joints.data,h.arm_frames*ARM_BONES*size_of(Pose_Joint),at) return false;
    clip_count=h.clips; arm_clip_first=h.clips; arm_clip_count=h.arm_clips;
    families:=string.["long","pistol","empty"];
    for family:0..2 for name,g:GAIT_NAMES gait_clips[family][g]=clip_find(tprint(name,families[family]),0,clip_count);
    for name,d:DEED_NAMES deed_clips[d]=clip_find(name,0,clip_count);
    return true;
}
clip_joint :: (clip:int,time:float,loop:bool,joint:int)->Pose_Joint {
    c:=*clips[clip]; t:=max(time,0);
    if loop && c.seconds>0 t=fmod(t,c.seconds);
    f:=min(t*CLIP_RATE,cast(float)(c.frames-1)); i:=cast(int)f; j:=min(i+1,c.frames-1); f-=cast(float)i;
    a:=*clip_joints[(c.first+i)*BONES+joint]; b:=*clip_joints[(c.first+j)*BONES+joint];
    r:Pose_Joint; r.at=v_mix(a.at,b.at,f); r.q=q_near(a.q,b.q,f); return r;
}

//
// What somebody does
//

LAYER_FADE :: 0.22;         // seconds from one clip into the next
Layer :: struct { clip:s16=-1; was:s16=-1; time,was_time,fade:float; loop,was_loop:bool; }
Body_State :: struct {
    legs,arms:Layer;
    life:u32;
    lean:float;             // how far the upper half looks up
    seated:bool;
    air:float;              // seconds off the ground
    landed:float;           // seconds that the knees still give after a fall
    // What a body does without thinking of it: the hips turn to where the feet go, the feet stay behind when the eyes turn,
    // the whole of it leans into a start, a stop and a bend, and a shot pushes the shoulder back.
    hips:float;             // around the vertical, against the way they look
    face:float; faced:bool; // where the feet point, in the world
    pace_f,pace_s:float;    // their speed a moment ago, by which one knows that it changes
    tip_f,tip_s:float;
    push:float; shots:u32;
}
turn_short :: (a:float)->float { r:=fmod(a,6.283185); if r>3.141593 r-=6.283185; if r< -3.141593 r+=6.283185; return r; }
// Everything of the above, once for each step
body_give :: (s:*Body_State,p:*Walker,a:*Act,dt:float,free:bool) {
    near :: (x:float,to:float,rate:float,dt:float)->float { return x+(to-x)*(1-exp(-rate*dt)); }
    if a.shots!=s.shots { if a.alive && a.gun && a.shots>s.shots && !s.seated s.push=min(1,s.push+(ifx a.gun==GUN_SG || a.gun==GUN_HUNT || a.gun==GUN_MAGNUM then 0.95 else 0.5)); s.shots=a.shots; }
    s.push=near(s.push,0,13,dt); s.landed=max(0,s.landed-dt);
    speed:=sqrt(p.side*p.side+p.forward*p.forward); yaw:=p.yaw+p.kick_yaw;
    if !free { s.hips=near(s.hips,0,10,dt); s.tip_f=near(s.tip_f,0,10,dt); s.tip_s=near(s.tip_s,0,10,dt); s.pace_f=p.forward; s.pace_s=p.side; s.face=yaw; s.faced=true; return; }
    if !s.faced { s.face=yaw; s.faced=true; s.pace_f=p.forward; s.pace_s=p.side; }
    want:float;
    if speed>0.4 { // between two of the four clips the hips make up for the rest of the angle
        ahead:=abs(p.forward); aside:=abs(p.side);
        if ahead>=aside { want=atan2(aside,ahead); if (p.side>0)==(p.forward>=0) want=-want; } else { want=atan2(ahead,aside); if (p.side>0)!=(p.forward>=0) want=-want; }
        want=clamp(want,-0.79,0.79); s.face=yaw;
    } else { // on the spot the feet follow only when the waist has turned far enough
        off:=turn_short(s.face-yaw); if abs(off)>0.7 || (abs(off)>0.05 && s.hips==0) s.face=yaw+clamp(off,-0.7,0.7);
        s.face=yaw+near(turn_short(s.face-yaw),0,2.2,dt); want=turn_short(s.face-yaw);
    }
    s.hips=near(s.hips,want,ifx speed>0.4 then 9.0 else 20.0,dt);
    gain_f:=p.forward-s.pace_f; gain_s:=p.side-s.pace_s; s.pace_f=near(s.pace_f,p.forward,5.5,dt); s.pace_s=near(s.pace_s,p.side,5.5,dt);
    low:=1-0.5*p.crouch; s.tip_f=near(s.tip_f,clamp(gain_f*0.045,-0.15,0.15)*low,12,dt); s.tip_s=near(s.tip_s,clamp(gain_s*0.045,-0.13,0.13)*low,12,dt);
}
layer_play :: (l:*Layer,clip:s16,loop:bool,dt:float,rate:float,at:float=-1) {
    if l.clip!=clip {
        // From one gait to the next the feet go on where they are.
        share:float; if l.loop && loop && l.clip>=0 share=fmod(l.time,clips[l.clip].seconds)/clips[l.clip].seconds;
        l.was=l.clip; l.was_time=l.time; l.was_loop=l.loop; l.fade=ifx l.clip<0 then 0.0 else 1.0;
        l.clip=clip; l.loop=loop; l.time=share*clips[clip].seconds;
    } else l.time+=dt*rate;
    if at>=0 l.time=at;
    l.fade=max(0,l.fade-dt/LAYER_FADE);
    if l.fade>0 && l.was_loop l.was_time+=dt*rate; // what goes still moves
}
layer_joint :: (l:*Layer,joint:int)->Pose_Joint {
    r:=clip_joint(l.clip,l.time,l.loop,joint); if l.fade<=0 || l.was<0 return r;
    o:=clip_joint(l.was,l.was_time,l.was_loop,joint); part:=l.fade*l.fade*(3-2*l.fade); r.at=v_mix(r.at,o.at,part); r.q=q_near(r.q,o.q,part); return r;
}
hand_family :: (gun:u32)->int { if !gun || gun_blade(gun) return FAMILY_EMPTY; if gun==GUN_MAGNUM || gun_pistol(gun) return FAMILY_PISTOL; return FAMILY_LONG; }

GAIT_WALK :: 2.2; GAIT_RUN :: 4.3; GAIT_SPRINT :: 6.4; GAIT_LOW :: 1.9; GAIT_CRAWL :: 1.0; // metres a second in the clips
gait_choose :: (p:*Walker)->Gait,float { // and how fast it goes
    speed:=sqrt(p.side*p.side+p.forward*p.forward);
    if p.prone { if speed<0.2 return .PRONE,1; return .CRAWL,speed/GAIT_CRAWL; }
    if p.jump_tick>0 || p.y>0.6 return .JUMP,1;
    way:=ifx abs(p.forward)>=abs(p.side) then (ifx p.forward>=0 then 0 else 1) else (ifx p.side<0 then 2 else 3);
    if p.crouch>0.5 { if speed<0.2 return .CROUCH,1; return cast(Gait)(cast(int)Gait.LOW_F+way),speed/GAIT_LOW; }
    if speed<0.2 return .STAND,1;
    if p.forward>5.4 return .SPRINT,speed/GAIT_SPRINT;
    if speed>3.1 return cast(Gait)(cast(int)Gait.RUN_F+way),speed/GAIT_RUN;
    return cast(Gait)(cast(int)Gait.WALK_F+way),speed/GAIT_WALK;
}
reload_deed :: (gun:u32,stage:u32)->Deed {
    empty:=ifx stage==RELOAD_EMPTY then 1 else 0;
    if gun==GUN_SG { if stage==RELOAD_CLOSE return .SHELL_CLOSE; return .SHELL_IN; }
    if gun==GUN_AK47 return cast(Deed)(cast(int)Deed.RELOAD_HEAVY+empty);
    if gun==GUN_HUNT return cast(Deed)(cast(int)Deed.RELOAD_BOLT+empty);
    if gun_bow(gun) return .BOW_DRAW;
    if gun==GUN_MAGNUM || gun_pistol(gun) return cast(Deed)(cast(int)Deed.RELOAD_PISTOL+empty);
    return cast(Deed)(cast(int)Deed.RELOAD_RIFLE+empty);
}
// Goes on by dt seconds. Most of it follows from the walker and the act, and only the gaits have clocks of their own.
body_step :: (s:*Body_State,p:*Walker,a:*Act,dt:float) {
    if s.life!=a.life { s.*=.{}; s.life=a.life; }
    both :: (s:*Body_State,d:Deed,loop:bool,dt:float,at:float=-1) { c:=deed_clips[d]; layer_play(*s.legs,c,loop,dt,1,at); layer_play(*s.arms,c,loop,dt,1,at); }
    s.seated=false; body_give(s,p,a,dt,a.alive && !a.seat && a.chute<=0 && !a.emote && p.roll==0 && p.stance_timer<=0 && !p.prone);
    lean:float=p.pitch+p.kick_pitch;
    if !a.alive { s.lean=0; both(s,cast(Deed)(cast(int)Deed.DIE_F+cast(int)(a.life%3)),false,dt,a.dead/60); return; }
    if a.seat {
        s.seated=true;
        if a.car==CAR_ATV && a.seat==1 both(s,.ATV,true,dt); else if a.seat==1 both(s,.DRIVE,true,dt);
        else if a.gun && (a.aiming || a.since<90) both(s,.RIDE_AIM,true,dt); else both(s,.RIDE,true,dt);
        s.lean=ifx a.seat>1 && a.gun then lean*0.7 else 0; return;
    }
    if a.chute>0 { s.lean=0; both(s,.CHUTE,true,dt); return; }
    if a.emote {
        e:=a.emote; if e<0 e=-e; d:Deed=.WAVE; if e==EMOTE_SIT_ID d=.SIT; else if e==2 d=.DANCE_1; else if e==3 d=.DANCE_2;
        s.lean=0; both(s,d,d!=.WAVE,dt,ifx d==.WAVE then a.emote_tick/60 else cast(float)-1); return;
    }
    if p.roll!=0 { s.lean=0; both(s,ifx p.roll<0 then Deed.ROLL_L else .ROLL_R,false,dt,clamp(cast(float)abs(p.roll)/60,0,1)); return; }
    if p.stance_timer>0 { s.lean=0; both(s,ifx p.prone then Deed.DOWN else .UP,false,dt,max(0,0.54-p.stance_timer)); return; }

    family:=hand_family(a.gun); g,rate:=gait_choose(p); legs:=gait_clips[family][g]; loop:=g!=.LAND;
    if g==.JUMP { s.air+=dt; if s.air>0.3 legs=gait_clips[family][Gait.FALL]; else loop=false; } else { if s.air>0.25 s.landed=0.3; s.air=0; }
    down:=s.landed>0 && g==.STAND; if down { legs=gait_clips[family][Gait.LAND]; loop=false; } // on the run the legs just go on
    layer_play(*s.legs,legs,loop,dt,rate);

    arms:=legs; arms_loop:=loop; arms_rate:=rate; at:float=-1; d:=-1;
    if !p.prone {
        if a.throwing { d=xx Deed.THROW; at=a.throw_tick/60; }
        else if a.punch>0 || a.strike && a.punch>=0 && a.punch<1 { d=ifx a.gun && gun_blade(a.gun) then cast(int)Deed.SLASH else ifx a.strike%2 then cast(int)Deed.PUNCH_L else cast(int)Deed.PUNCH_R; at=a.punch/60; }
        else if a.reloading { r:=reload_deed(a.gun,a.stage); d=xx r; at=a.reload/max(1,cast(float)a.reload_length)*clips[deed_clips[r]].seconds; }
        else if a.heal { d=ifx a.heal==2 then cast(int)Deed.MEDKIT else cast(int)Deed.BANDAGE; at=fmod(a.heal_tick/60,clips[deed_clips[d]].seconds); }
        else if a.cough_left>0 && !a.gun { d=xx Deed.COUGH; at=a.cough/60; }
        else if a.gun==GUN_HUNT && a.shots && a.since<108 && a.since>12 { d=xx Deed.BOLT; at=(a.since-12)/60; }
        else if a.gun==GUN_SG && a.shots && a.since<45 && a.since>4 { d=xx Deed.PUMP; at=(a.since-4)/60; }
        else if g!=.SPRINT && ((a.gun && !gun_blade(a.gun) && (a.aiming || a.since<90)) || a.ready_throw) { arms=gait_clips[family][Gait.AIM]; arms_loop=true; arms_rate=1; }
        if d>=0 { arms=deed_clips[d]; arms_loop=false; arms_rate=1; }
    }
    layer_play(*s.arms,arms,arms_loop,dt,arms_rate,at);
    want:=ifx p.prone then cast(float)0 else ifx g==.SPRINT then lean*0.35 else lean;
    s.lean+=(want-s.lean)*min(1,dt*18);
}

// From the joints of a clip into the world. The upper half stands on the hips of the legs, and leans around them.
Body_Frame :: struct { at:V3; turn,legs,lean,bend:Quat; hips,shift,chest:V3; push:float; }
body_frame :: (s:*Body_State,at:V3,turn:Quat)->Body_Frame {
    f:Body_Frame; f.at=at; f.turn=turn; f.hips=layer_joint(*s.legs,J_HIPS).at;
    f.shift=v_add(f.hips,layer_joint(*s.arms,J_HIPS).at,-1);
    // Their own ahead is +Z, so up is a turn around -X. The waist takes one half of it and the chest the other.
    f.lean=axis_q(-s.lean*0.5-s.push*0.035,0); f.bend=axis_q(-s.lean*0.5-s.push*0.06,0); f.push=s.push;
    f.chest=layer_joint(*s.arms,J_CHEST).at;
    tip:=compose_q(axis_q(s.tip_f,0),axis_q(s.tip_s,2)); f.turn=compose_q(turn,tip); f.legs=compose_q(f.turn,axis_q(s.hips,1));
    return f;
}
body_upper :: (f:*Body_Frame,joint:int,j:Pose_Joint)->Pose_Joint {
    r:Pose_Joint; at:=j.at; q:=j.q;
    if joint!=J_SPINE { at=v_add(f.chest,rot(f.bend,v_add(j.at,f.chest,-1))); at[2]-=f.push*0.025; q=compose_q(f.bend,j.q); }
    v:=v_add(v_add(at,f.shift),f.hips,-1);
    r.at=v_add(f.at,rot(f.turn,v_add(f.hips,rot(f.lean,v)))); r.q=compose_q(f.turn,compose_q(f.lean,q)); return r;
}
body_lower :: (f:*Body_Frame,j:Pose_Joint)->Pose_Joint { r:Pose_Joint; r.at=v_add(f.at,rot(f.legs,j.at)); r.q=compose_q(f.legs,j.q); return r; }

// Where somebody stands, sits or hangs, and which way their ahead points
body_place :: (p:*Walker,a:*Act,id:u32)->V3,Quat {
    c,seat:=vehicle_ride(id);
    if seat {
        x,y,z:=vehicle_socket(c,seat); face:float; if car_seat_back(c.kind,seat) face=cast(float)3.1415927;
        turn:=compose_q(axis_q(c.angle,1),compose_q(axis_q(-c.pitch,0),compose_q(axis_q(c.roll,2),axis_q(face,1))));
        return v_add(.[x,y,z],rot(turn,.[0,-SEAT_HIPS,0])),turn;
    }
    at:V3=.[p.x,p.ground+p.y,p.z];
    if a.alive && a.chute>0 {
        c:=1.55*cos(a.chute_nose); s:=1.55*sin(a.chute_nose);
        q:=compose_q(compose_q(axis_q(a.chute_facing,1),axis_q(a.chute_nose,0)),axis_q(cast(float)3.1415927,1));
        return .[at[0]-s*sin(a.chute_facing),at[1]+1.55-c,at[2]-s*cos(a.chute_facing)],q;
    }
    return at,axis_q(p.yaw+p.kick_yaw+cast(float)3.1415927,1);
}
SEAT_HIPS :: 0.54; // of `drive` and `ride` above their own ground

//
// What can be hit: capsules between these points
//
Hit_Part :: struct { a,b:int; radius:float; region:int; } // region 0 legs, 1 body and arms, 2 head
H_CROWN :: JOINTS; H_TOES_L :: JOINTS+1; H_TOES_R :: JOINTS+2; HIT_POINTS :: JOINTS+3;
HIT_HEAD_RADIUS :: 0.108; HIT_CHEST_RADIUS :: 0.174;
HIT_PARTS :: Hit_Part.[
    .{J_HEAD,H_CROWN,HIT_HEAD_RADIUS,2}, .{J_CHEST,J_HEAD,HIT_CHEST_RADIUS,1}, .{J_HIPS,J_CHEST,0.165,1}, .{J_THIGH_L,J_THIGH_R,0.13,1}, .{J_UPPER_L,J_UPPER_R,0.117,1},
    .{J_UPPER_L,J_LOWER_L,0.075,1}, .{J_LOWER_L,J_HAND_L,0.066,1}, .{J_THIGH_L,J_SHIN_L,0.1,0}, .{J_SHIN_L,J_FOOT_L,0.08,0}, .{J_FOOT_L,H_TOES_L,0.07,0},
    .{J_UPPER_R,J_LOWER_R,0.075,1}, .{J_LOWER_R,J_HAND_R,0.066,1}, .{J_THIGH_R,J_SHIN_R,0.1,0}, .{J_SHIN_R,J_FOOT_R,0.08,0}, .{J_FOOT_R,H_TOES_R,0.07,0}
];
Hit_Joints :: [HIT_POINTS]V3;
hit_joints :: (s:*Body_State,at:V3,turn:Quat,out:*Hit_Joints) {
    f:=body_frame(s,at,turn);
    for j:0..JOINTS-1 {
        if (j>=J_THIGH_L && j<=J_TOE_L) || j>=J_THIGH_R || j==J_HIPS out.*[j]=body_lower(*f,layer_joint(*s.legs,j)).at;
        else {
            r:=body_upper(*f,j,layer_joint(*s.arms,j)); out.*[j]=r.at;
            if j==J_HEAD { out.*[J_HEAD]=v_add(r.at,rot(r.q,.[0,0.06,0.015])); out.*[H_CROWN]=v_add(r.at,rot(r.q,.[0,0.135,0.015])); }
        }
    }
    for side:0..1 { ball:=out.*[ifx side then J_TOE_R else J_TOE_L]; ankle:=out.*[ifx side then J_FOOT_R else J_FOOT_L]; out.*[H_TOES_L+side]=v_add(ball,v_unit(v_add(ball,ankle,-1)),0.05); }
}
// Leave 32 mm of overlap between the chest's cap and the head in any pose.
hit_chest :: (spine:V3,head:V3)->V3 {
    SEPARATION :: HIT_HEAD_RADIUS+HIT_CHEST_RADIUS-0.032;
    down:=v_add(spine,head,-1); n:=v_len(down); if n<=SEPARATION return spine; return v_add(head,down,SEPARATION/n);
}
