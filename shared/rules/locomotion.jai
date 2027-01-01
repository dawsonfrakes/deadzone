// Shared 60 Hz on-foot movement from simulation.lua, stance.lua and jump.lua.
// Command axes are positive right and forward. C, Z and Space are one-tick
// edges. Shift and Ctrl are held. first_person is the absolute view mode.
// The weapon is the free-play AR at hip. World contacts belong to the caller.
Motion_Input :: struct {
    side,forward,yaw,pitch:float;
    sprint,crouch,prone,jump,first_person,ctrl,aim:bool;
    seen:u32; // the moment on the screen, in sixteenths of a tick
    orbit,tilt:float; // free look, sent with Interact only. It never turns the body.
}
Walker :: struct {
    x,z,ground,y,yaw,pitch,crouch,flat,vy,side,forward,jump_tick,stance_timer:float;
    takeoff,fall_tick,stride,stance_hold,roll,slide_window:int;
    prone,first_person,moving_jump,held_ctrl,stance_low,toggled,slide_jump:bool;
    // Preserve sub-ULP displacements when integrating this far from the middle.
    dx_error,dz_error:float;
    // Gun kick on top of the look angles, raised sights from 0 to 1 and the
    // weapon in hand. They move the camera, so they travel with the body.
    kick_pitch,kick_yaw,zoom:float;
    held:u32;
}

// Original AR height tracks from game/data/stanceheight.table.
walk_down : [36]float=.[-0.00000,0.00000,0.00000,0.00000,0.00000,0.00000,0.00000,0.00391,0.01053,0.05140,0.12750,0.20143,0.31432,0.46301,0.61517,0.74836,0.86052,0.94573,0.95416,0.95416,0.95547,0.96305,0.97293,0.98090,0.98581,0.99031,0.99404,0.99704,0.99852,0.99852,0.99852,0.99852,0.99852,0.99916,0.99976,1.00000];
walk_lowdown : [36]float=.[-0.00000,-0.00000,-0.00000,-0.00000,-0.00000,-0.00000,0.00418,0.01654,0.03743,0.03743,0.03743,0.03743,0.03743,0.05697,0.29055,0.53908,0.74649,0.90271,0.91339,0.91339,0.91345,0.92827,0.94698,0.96293,0.97222,0.98090,0.98848,0.99390,0.99712,0.99712,0.99712,0.99712,0.99712,0.99836,0.99953,1.00000];
walk_rise : [31]float=.[1.00000,0.99958,0.99857,0.99752,0.99648,0.99568,0.99488,0.99432,0.99232,0.99042,0.98876,0.98598,0.98067,0.97351,0.95617,0.92308,0.87244,0.80924,0.73810,0.64870,0.53849,0.42295,0.30846,0.20600,0.12697,0.07401,0.04171,0.02316,0.01168,0.00364,0.00000];
walk_lowrise : [31]float=.[1.00000,0.99919,0.99723,0.99517,0.99316,0.99161,0.99005,0.98895,0.98506,0.98138,0.97816,0.97275,0.96244,0.94851,0.91628,0.85612,0.76410,0.64938,0.52038,0.37341,0.21581,0.07100,0.00000,0.00000,0.00000,0.00000,0.00000,0.00000,0.00000,0.00000,0.00000];

walk_curve :: (curve:[]float,t:float)->float {
    if t>=1 return curve[curve.count-1];
    if t<=0 return curve[0];
    u:=t*cast(float)(curve.count-1); i:=cast(int)u;
    return curve[i]+(curve[i+1]-curve[i])*(u-cast(float)i);
}
walk_stance :: (p:*Walker) {
    t:=1-p.stance_timer/0.54;
    if p.prone {
        if p.stance_low p.flat=walk_curve(walk_lowdown,t);
        else p.flat=walk_curve(walk_down,t);
    } else {
        if p.stance_low p.flat=walk_curve(walk_lowrise,t);
        else p.flat=walk_curve(walk_rise,t);
    }
    p.crouch=0;
    if p.stance_low p.crouch=1-p.flat;
}
walk_abs :: (v:float)->float { if v<0 return -v; return v; }
walk_approach :: (v:float,goal:float,rate:float)->float {
    if goal-v>rate/60 return v+rate/60;
    if v-goal>rate/60 return v-rate/60;
    return goal;
}
walk_slow:float; // deceleration while raising the sights
walk_drive :: (value:float,target:float,rate:float,grounded:bool,low:bool,released:bool,total:float)->float {
    if !grounded return walk_approach(value,target,rate);
    v:=value;
    if walk_abs(v)<0.0000001 v=0;
    speed:=walk_abs(v); cruise:=walk_abs(target);
    if cruise>0 && v*target>=0 {
        if speed>=cruise {
            if walk_slow>0 return walk_approach(v,target,walk_slow);
            return walk_approach(v,target,rate);
        }
        if speed<cruise*0.075-0.0000001 return walk_approach(v,target,cruise*3);
        return walk_approach(v,target,cruise*10.8);
    }
    if !v return 0;
    brake:float=36;
    if low brake=25.2;
    if cruise>0 brake*=3;
    else if total>4.0000001 brake=72;
    if released brake*=speed/total;
    return walk_approach(v,0,brake);
}
walk_jump_clock :: (p:*Walker,airborne:bool) {
    clip:float=24; windup:float=30; recovery:float=27;
    if p.moving_jump { clip=6; windup=10; recovery=9; }
    if p.slide_jump windup=clip; // the hotbar slide keeps its clip clock
    start:=1+clip; landing:=start+47;
    if p.prone || p.stance_timer>0 {
        p.jump_tick=0; p.fall_tick=0; p.slide_jump=false;
    } else if p.takeoff>0 && p.y==0 {
        p.jump_tick=start-cast(float)p.takeoff*clip/windup; if p.jump_tick<1 p.jump_tick=1; // a draw adds up to four ticks
        p.fall_tick=0;
    } else if p.y>0 {
        if p.jump_tick==0 || !airborne || p.slide_jump {
            p.jump_tick=start+cast(float)cast(int)((6.4-p.vy)*60/16+0.5);
            p.fall_tick=0;
        } else if p.jump_tick<start p.jump_tick=start;
        else p.jump_tick+=1;
        p.takeoff=0; p.slide_jump=false; // a real ledge always takes over
        if p.jump_tick>landing p.jump_tick=landing;
        if p.vy<0 p.fall_tick+=1; else p.fall_tick=0;
    } else if p.slide_jump {
        p.jump_tick+=1; if p.jump_tick>landing p.jump_tick=landing;
        if p.jump_tick>=start+24 p.fall_tick+=1;
        if p.fall_tick>=60 p.slide_jump=false;
    } else if airborne p.jump_tick=landing;
    else if p.jump_tick>0 {
        p.jump_tick+=1;
        if p.jump_tick>=landing+recovery { p.jump_tick=0; p.fall_tick=0; }
    }
}
// Weapon handling that slows the feet. The default is a rifle at the hip.
Walk_Hold :: struct { aiming,recent:bool; zoom:float; speed:float=1; }
// Vertical speed of the last hard landing, for the authority's fall damage.
walk_impact:float;
walk_tick :: (p:*Walker,input:Motion_Input,hold:Walk_Hold=.{}) {
    walk_stride(p,walk_posture(p,input),hold);
}
// Rules the player asked for after the traces were recorded: running out of
// prone, the backward step up, slow feet behind a swing, an eased crouch,
// reloads that a shot or a switch ends, treatment that goes on through a
// switch, legs that turn smoothly, a lowered bow that leaves the back alone
// and a short jump that lands on the edge of a low wall. The trace tests turn
// them off to compare the rest.
walk_choices:=true;
RISE_RUN :: 33; // the .54 s pose of getting up
// Faster than a jog. Nobody works on something with both hands at this speed.
walk_fast :: (p:*Walker)->bool { return p.side*p.side+p.forward*p.forward>4.5*4.5; }
// The first second of a stance change kept both hands busy in January. Fists and blades still wait for it.
walk_busy :: (p:*Walker)->bool {
    if !p.prone return p.stance_hold>25 || p.stance_timer>0;
    if p.stance_low return p.stance_hold>17;
    return p.stance_hold>32;
}
// The owner asked that guns load, change and aim while lying down and getting up.
hands_busy :: (p:*Walker)->bool { return !walk_choices && walk_busy(p); }
// What the hotbar did on this tick. From and to are items, 0 for empty hands.
Weapon_Pick :: struct { drawn,switched,direct,swap,queued:bool; from,to,delay:u32; }
// Space before a direct switch at rest. The last grounded swap came at 386 ms.
walk_interrupted :: (p:*Walker,from:u32,to:u32)->bool {
    elapsed:=30-p.takeoff; if p.moving_jump || p.slide_jump || elapsed<4 || elapsed>23 return false;
    if to==0 return from==1 || from==3;
    if to==1 return from==0 || from==3 || (from==45 && elapsed>=6);
    if to==3 return (from==0 && elapsed>=6) || (from==1 && p.first_person && elapsed>=5);
    return from==1 && to==45 && elapsed>=6;
}
walk_posture :: (p:*Walker,input:Motion_Input,reloading:=false)->Motion_Input {
    cmd:=walk_look(p,input,reloading); walk_leap(p,cmd); return cmd;
}
// simulation.lua works in this order: look and clocks, the hotbar, stance and
// jump, then the rest of the weapon and the feet.
walk_look :: (p:*Walker,input:Motion_Input,reloading:=false)->Motion_Input {
    cmd:=input;
    p.yaw=cmd.yaw; p.pitch=cmd.pitch; p.first_person=cmd.first_person;
    if p.pitch>1.40 p.pitch=1.40;
    if p.pitch< -1.34 p.pitch= -1.34;
    if p.roll==60 || p.roll== -60 { p.roll=0; p.side=0; }
    if p.roll!=0 {
        if p.roll>0 p.roll+=1; else p.roll-=1;
    } else if cmd.sprint && cmd.side!=0 && cmd.forward==0 && p.prone && !reloading &&
              !p.stance_timer && (walk_choices || !p.stance_hold) && !p.y && !p.vy {
        if cmd.side>0 p.roll=1; else p.roll= -1;
    }
    if p.roll!=0 { blank:Motion_Input; cmd=blank; }
    if p.stance_timer>0 {
        p.stance_timer-=1.0/60;
        if p.stance_timer<=0 { p.stance_timer=0; walk_stance(p); }
    }
    if p.stance_hold>0 p.stance_hold-=1;
    return cmd;
}
walk_leap :: (p:*Walker,cmd:Motion_Input,pick:Weapon_Pick=.{}) {
    can_slide:=p.slide_window>0; if can_slide p.slide_window-=1;
    if pick.switched { can_slide=true; p.slide_window=ifx pick.direct then 3 else 12; }
    // The owner asked that getting up and lying down answer at once. The rest of
    // the hold is for fists and blades alone, see walk_busy.
    ready:=p.y==0 && p.takeoff==0 && p.stance_timer==0 && (p.stance_hold==0 || walk_choices);
    rise_low:=cmd.ctrl || cmd.crouch;
    stand:=cmd.jump && ready && !rise_low && (p.prone || p.toggled);
    rise:=p.prone && (stand || cmd.crouch || (cmd.ctrl && !p.held_ctrl) || (cmd.sprint && cmd.forward>0));
    p.held_ctrl=cmd.ctrl;
    total2:=p.side*p.side+p.forward*p.forward;
    reach:float64=1.8; if rise_low reach=1.30;
    if ready && (cmd.prone || rise) && (!p.prone || walk_clear(p,reach)) {
        p.stance_low=(p.prone && rise_low) || (!p.prone && p.crouch>0.5);
        p.prone=!p.prone; p.toggled=false; p.stance_timer=0.54;
        // Rising to run lets go of the ground as soon as the body is upright.
        p.stance_hold=ifx walk_choices && rise && !stand && !rise_low && cmd.sprint && cmd.forward>0 then RISE_RUN else 85;
        if p.prone {
            if total2>1.000001 p.stance_hold=0;
            else if p.stance_low p.stance_hold=77;
            else p.stance_hold=92;
        }
    }
    if cmd.crouch && !p.prone p.toggled=!p.toggled;
    released:=cmd.side==0 && cmd.forward==0;
    if stand { if p.toggled && walk_clear(p,1.8) p.toggled=false; }
    else if cmd.jump && ready && p.vy==0 && !p.prone && !p.stance_timer {
        moving:=!released || total2>1.000001;
        recovering:=p.moving_jump && !p.slide_jump && p.jump_tick>=54 && p.jump_tick<60;
        // Switching with Space launched on forward runs and standing draws.
        // Only putting the weapon away stayed grounded at rest.
        sprint:=cmd.sprint && cmd.forward>0; jog:=cmd.forward>0 && cmd.side==0 && !cmd.sprint && !rise_low && !cmd.aim;
        launch:=pick.direct && ((!moving && pick.to) || sprint || jog);
        later:=pick.queued && (sprint || (!moving && pick.delay>30));
        slide:=can_slide && !launch && !later;
        if slide || !moving || !recovering {
            p.slide_jump=slide; p.slide_window=0; p.moving_jump=moving;
            if moving p.takeoff=ifx slide then 6 else 10; else p.takeoff=ifx slide then 24 else 30;
            if launch { if pick.swap p.takeoff=ifx moving then 12 else 34; else if !jog p.takeoff+=2; }
        }
    } else if p.takeoff>0 {
        p.takeoff-=1;
        if p.y>0 p.takeoff=0;
        else if pick.direct && walk_interrupted(p,pick.from,pick.to) { p.takeoff=0; p.jump_tick=0; p.slide_window=0; }
        else if !p.takeoff && !p.slide_jump p.vy=6.4;
    }
}
walk_stride :: (p:*Walker,cmd:Motion_Input,hold:Walk_Hold=.{}) {
    released:=cmd.side==0 && cmd.forward==0;
    total2:=p.side*p.side+p.forward*p.forward;
    running:=cmd.forward>0 && cmd.sprint && !p.stance_timer && !p.prone && !hold.aiming && !hold.recent;
    low:=!p.prone && (p.toggled || cmd.ctrl);
    // Keep the toggle under low cover and retry as the player moves clear.
    if running && low { if walk_clear(p,1.8) { low=false; p.toggled=false; } }
    else if !p.prone && p.crouch>0.5 && !low low=!walk_clear(p,1.8);
    if low running=false;
    if p.stance_timer>0 walk_stance(p);
    else {
        target:float;
        if low target=1;
        if walk_choices {
            // Eased at both ends, about 10 ticks from end to end, so quick
            // taps turn around without a jump.
            most:=0.045+0.36*p.crouch*(1-p.crouch);
            if target-p.crouch>most p.crouch+=most; else if p.crouch-target>most p.crouch-=most; else p.crouch=target;
        } else p.crouch+=(target-p.crouch)*cast(float)0.23407166; // 1 - exp(-16/60)
        if p.prone p.flat=1; else p.flat=0;
    }
    speed:float=4;
    if walk_choices && p.stance_timer>0 {
        if low || (p.prone && p.stance_low) speed=2.8; speed=1.6+(speed-1.6)*(1-p.flat); // between a walk and a crawl with the body's height
    } else if p.stance_hold>0 && !walk_choices speed=0;
    else if p.prone speed=1.6;
    else if low speed=2.8;
    else if running speed=6;
    if running && p.moving_jump && (p.vy>0 || p.y>0) speed=5.55;
    steady:=hold.zoom; if hold.aiming steady=1;
    speed*=1-(1-hold.speed)*steady;
    len2:=cmd.side*cmd.side+cmd.forward*cmd.forward;
    if len2>1 speed/=cast(float)sqrt_fn(len2);
    rate:float=14.5; if cmd.forward>0 || p.forward>0 rate=19;
    grounded:=!p.y && !p.vy && !p.stance_timer && !p.prone && (hold.aiming || hold.zoom==0);
    walk_slow=0; if hold.aiming walk_slow=42;
    total:=cast(float)sqrt_fn(total2);
    p.side=walk_drive(p.side,cmd.side*speed,14.5,grounded,low,released,total);
    p.forward=walk_drive(p.forward,cmd.forward*speed,rate,grounded,low,released,total);
    if p.roll!=0 {
        p.side=1.72; if p.roll<0 p.side= -1.72;
        p.forward=0;
    }

    walk_travel(p,released);
}
// simulation.lua movePlayer. The residual keeps sub-ULP displacement when
// integrating this far from the middle.
walk_travel :: (p:*Walker,released:bool) {
    airborne:=p.y>0 || p.vy>0;
    old_feet:=cast(float64)p.ground+p.y;
    cs:=cos_fn(p.yaw); sn:=sin_fn(p.yaw);
    x:=cast(float64)p.x+p.dx_error; z:=cast(float64)p.z+p.dz_error;
    nx,nz,floor_y:=walk_bodies_move(p,x,z,(p.side*cs-p.forward*sn)/60,(-p.forward*cs-p.side*sn)/60);
    if walk_choices && p.y>0 && p.vy<=0 floor_y=walk_catch(nx,nz,floor_y,old_feet,cast(float64)p.crouch+p.flat*2.36);
    if floor_y<cast(float64)p.ground-0.35 || p.y>0 {
        p.y=cast(float)(cast(float64)p.y+p.ground-floor_y);
        if p.y<0 p.y=0;
    }
    p.ground=cast(float)floor_y;
    moving:=nx!=x || nz!=z;
    p.x=cast(float)nx; p.dx_error=cast(float)(nx-p.x);
    p.z=cast(float)nz; p.dz_error=cast(float)(nz-p.z);
    p.vy-=16.0/60;
    limit:float=1000000000;
    if p.vy>0 limit=cast(float)walk_ceiling(nx,nz,p.ground,p.y,p.crouch);
    p.y+=p.vy/60;
    if p.y<0 p.y=0;
    if p.y>limit p.y=limit;
    walk_bodies_vertical(p,cast(float)old_feet);
    if p.y==limit p.vy=0;
    if p.y<0.0000001 {
        if airborne && p.vy<walk_impact walk_impact=p.vy;
        p.vy=0; p.y=0;
    }
    walk_jump_clock(p,airborne);
    if !moving && released { p.side=0; p.forward=0; }
    if moving && p.side*p.side+p.forward*p.forward>=0.05 && !p.y && !p.takeoff && !p.stance_timer && !p.roll p.stride+=1;
    else p.stride=0;
}
// Raised binoculars look through the eyes from either camera.
walk_eyes :: (p:*Walker)->bool { return p.first_person || (p.held==18 && p.zoom>0); }
walk_arm :: (p:*Walker)->float {
    if p.roll!=0 return 1.58;
    if !p.held || p.held>GUNS return 1.64-0.93*p.flat;
    s:=*gun_specs[p.held-1]; a:=*s.arm;
    aimed:=a.*[0]+(a.*[1]-a.*[0])*p.crouch;
    aimed+=(a.*[2]-aimed)*p.flat;
    hip:=s.hip+(s.prone-s.hip)*p.flat;
    return hip+(aimed-hip)*p.zoom;
}
walk_eye :: (p:*Walker)->float {
    if walk_eyes(p) return p.ground+p.y+1.66-0.56*p.crouch-1.27*p.flat;
    height:=1.86-0.40*p.crouch-1.25*p.flat+p.y-walk_arm(p)*cast(float)sin_fn(p.pitch+p.kick_pitch);
    if height<0.18 height=0.18;
    return p.ground+height;
}
// Direction of the crosshair, including the kick.
walk_look :: (p:*Walker)->V3 {
    a:=p.yaw+p.kick_yaw; b:=p.pitch+p.kick_pitch; cp:=cast(float)cos_fn(b);
    return .[-cast(float)sin_fn(a)*cp,cast(float)sin_fn(b),-cast(float)cos_fn(a)*cp];
}
// Where the eyes point for Interact. The owner asked that doors, loot and cars
// answer to what free look is on.
walk_glance :: (p:*Walker,m:Motion_Input)->Walker {
    look:=p.*; look.yaw=m.yaw+m.orbit; look.first_person=m.first_person;
    look.pitch=m.pitch+m.tilt; if look.pitch>1.40 look.pitch=1.40; if look.pitch< -1.34 look.pitch= -1.34;
    return look;
}
// An emote pulls the chase camera back and Sit lowers both views.
walk_emoting:bool; walk_sit:float;
walk_camera :: (p:*Walker,orbit:float=0,tilt:float=0)->float,float,float { // the last two are free look
    bend:=walk_fold(p);
    if walk_eyes(p) {
        eyes:=walk_eye(p)-walk_sit; low:=p.ground+p.y+1.66-bend.drop; if bend.drop>0 && low<eyes eyes=low;
        return p.x+bend.x,eyes,p.z+bend.z;
    }
    // simulation.lua view. Clip the arm from the pivot above the head.
    arm:=walk_arm(p); if walk_emoting arm=2.65; b:=p.pitch+p.kick_pitch+tilt; a:=p.yaw+p.kick_yaw+orbit; cp:=cast(float)cos_fn(b);
    cs:=cast(float)cos_fn(a); sn:=cast(float)sin_fn(a);
    dx:=arm*cp*sn+0.078*cs; dy:= -arm*cast(float)sin_fn(b); dz:=arm*cp*cs-0.078*sn;
    pivot:=1.86-0.40*p.crouch-1.25*p.flat;
    if walk_emoting { low:=1.24-0.35*p.crouch-0.5*walk_sit; if low<pivot pivot=low; }
    if bend.drop>0 && 1.86-bend.drop<pivot pivot=1.86-bend.drop;
    pivot+=p.y;
    keep:=walk_arm_clip(p.x+bend.x,p.ground+pivot,p.z+bend.z,dx,dy,dz);
    height:=pivot+dy*keep; if height<0.18 height=0.18;
    return p.x+bend.x+dx*keep,p.ground+height,p.z+bend.z+dz*keep;
}

// Free-play AR, flat ground, starting at rest. Values sampled with the
// bundled LÖVR simulation, plus motion invariants in tools/tests/movement.lua.
walk_checks :: ()->bool {
    p:Walker; cmd:Motion_Input; cmd.forward=1; cmd.first_person=true;
    for i:0..59 walk_tick(*p,cmd);
    if walk_abs(p.z+cast(float)3.7566667)>0.00002 || p.forward!=4 return false;
    cmd.forward=0;
    for i:0..30 walk_tick(*p,cmd);
    if walk_abs(p.z+cast(float)3.9466667)>0.00002 || p.forward!=0 return false;
    blank:Walker; p=blank;
    cmd.forward=1; cmd.sprint=true;
    for i:0..90 {
        cmd.jump=i==0;
        walk_tick(*p,cmd);
        if i==10 && (p.jump_tick!=7 || walk_abs(p.y-cast(float)0.10222222)>0.00001) return false;
        if i==33 && walk_abs(p.y-cast(float)1.2266667)>0.00001 return false;
        if i==57 && (p.y!=0 || p.jump_tick!=55) return false;
    }
    if walk_abs(p.z+cast(float)8.3847222)>0.00002 return false;
    p=blank; cmd.forward=0; cmd.prone=true;
    for i:0..92 {
        walk_tick(*p,cmd); cmd.prone=false;
        if i==10 && walk_abs(walk_eye(*p)-cast(float)1.4227303)>0.00001 return false;
    }
    if !p.prone || p.flat!=1 || p.stance_hold!=0 return false;
    cmd.side=1;
    for i:0..119 walk_tick(*p,cmd);
    if walk_abs(p.x-3.44)>0.00001 return false;
    cmd.side=0; cmd.jump=true; walk_tick(*p,cmd);
    if p.prone || p.takeoff!=0 || p.stance_hold!=85 return false;
    return true;
}
