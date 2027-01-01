//
// Draws people, what they wear and hold, and one's own hands
//

WEAR :: string.["body","head","hair","shirt","pants","shoes","gloves","helmet_tactical","helmet_motorcycle","mask","vest_makeshift","vest_laminated","pack_small","pack_military","pack_waist","ghillie"];
Wear :: enum { BODY; HEAD; HAIR; SHIRT; PANTS; SHOES; GLOVES; HELMET; HELMET_MOTORCYCLE; MASK; VEST; VEST_LAMINATED; PACK; PACK_MILITARY; PACK_WAIST; GHILLIE; }
wear_models: [2][16] s16;
arms_models: [3] s16;                 // skin, sleeves and gloves
chute_model: s16;
people_models_open :: () {
    for name,i:WEAR { wear_models[0][i]=body_named(tprint("a_%",name)); wear_models[1][i]=body_named(tprint("b_%",name)); }
    arms_models[0]=body_named("arms_body"); arms_models[1]=body_named("arms_shirt"); arms_models[2]=body_named("arms_gloves");
    chute_model=body_named("parachute");
    for name,i:ARM_NAMES arm_clips[i]=clip_find(name,arm_clip_first,arm_clip_count);
}
body_states: [NET_SLOTS+1] Body_State;        // of each place in the match
body_hands:  [NET_SLOTS+1] V3;                // where muzzles are, for shots
body_seen:   [NET_SLOTS+1] bool;

// People dress in colors of their own, so that one tells them apart.
SHIRT_TINTS :: V3.[.[1,1,1],.[0.85,0.95,1.1],.[1.12,0.9,0.75],.[0.88,1.08,0.8],.[1.1,1.02,0.78],.[0.82,0.84,0.9],.[1.05,0.85,1.1],.[0.95,1.05,1]];
PANTS_TINTS :: V3.[.[1,1,1],.[1,0.94,0.84],.[0.84,0.9,1],.[1.08,1.02,0.92],.[0.76,0.76,0.78]];

Q_TURNED : Quat : .[0,1,0,0];           // what is ahead of the file is +Z, and ahead of a camera -Z

person_draw :: (id:u32,p:*Walker,a:*Act,f:*Fighter,mode:Body_Mode) {
    at,turn:=body_place(p,a,id); s:=*body_states[id]; body_step(s,p,a,min(delta,0.1));
    sex:=cast(int)(id&1); rig:=*body_rigs[body_models[wear_models[sex][0]].rig]; first:=bones_take(BONES); if first<0 return;
    fr:=body_frame(s,at,turn); d2:=(at[0]-camera.position.x)*(at[0]-camera.position.x)+(at[2]-camera.position.z)*(at[2]-camera.position.z);
    fine:=d2<60*60; grips:[2]Pose_Joint; chest,hand,hand_l:Pose_Joint;
    for j:0..BONES-1 {
        if !fine && j>JOINTS { // fingers from afar go with the hand
            host:=finger_host(j); if host { card_bones[first+j]=card_bones[first+host]; continue; }
        }
        legs:=j==J_HIPS || j==JOINTS || (j>=J_THIGH_L && j<=J_TOE_L) || (j>=J_THIGH_R && j<=J_TOE_R) || j==J_KNEE_L || j==J_KNEE_R;
        world:=ifx legs then body_lower(*fr,layer_joint(*s.legs,j)) else body_upper(*fr,j,layer_joint(*s.arms,j));
        bone_set(first+j,cast(int)rig.first+j,world);
        if j==J_GRIP_R grips[0]=world; if j==J_GRIP_L grips[1]=world;
    }
    l:=look_of(f); m:=wear_models[sex]; shirt:=SHIRT_TINTS; pants:=PANTS_TINTS;
    worn :: (l:*Look,slot:u32)->bool { return ((l.worn>>slot)&1)!=0; }
    tactical:=worn(*l,4); motorcycle:=worn(*l,28);
    body_add(m[Wear.BODY],first,mode);
    if !motorcycle body_add(m[Wear.HEAD],first,mode);
    if !tactical && !motorcycle body_add(m[Wear.HAIR],first,mode);
    body_add(m[Wear.SHIRT],first,mode,shirt[(id*5)%8]); body_add(m[Wear.PANTS],first,mode,pants[(id*3)%5]);
    if f.stash.feet body_add(m[Wear.SHOES],first,mode);
    if id%3==0 body_add(m[Wear.GLOVES],first,mode);
    if id%7==2 && !motorcycle body_add(m[Wear.MASK],first,mode);
    if tactical body_add(m[Wear.HELMET],first,mode); if motorcycle body_add(m[Wear.HELMET_MOTORCYCLE],first,mode);
    if worn(*l,6) body_add(m[Wear.VEST],first,mode); if worn(*l,7) body_add(m[Wear.VEST_LAMINATED],first,mode);
    if worn(*l,19) body_add(m[Wear.PACK],first,mode); if worn(*l,20) body_add(m[Wear.PACK_MILITARY],first,mode);
    body_add(m[Wear.PACK_WAIST],first,mode);
    if worn(*l,22) body_add(m[Wear.GHILLIE],first,mode);

    // What is in the hands
    if a.alive && !(a.seat==1) && a.chute<=0 && !a.emote && !p.roll held_draw(a,*grips[0],*grips[1],mode,id);
    if a.alive && a.chute>0 chute_draw(at,turn,a.chute,mode);
}
finger_host :: (j:int)->int { // the hand that it belongs to, in the order of .pack/bake_people.py
    if j>=24 && j<=33 return J_HAND_L; if j>=35 && j<=44 return J_HAND_R; return 0;
}
held_draw :: (a:*Act,right:*Pose_Joint,left:*Pose_Joint,mode:Body_Mode,id:u32) {
    body_hands[id]=right.at;
    if a.throwing || a.ready_throw {
        if !a.throwing || a.throw_tick<cast(float)THROW_RELEASE[a.throw_kind] thing_add(item_models[16+a.throw_kind],right.at,right.q,mode); return;
    }
    if a.glasses { thing_add(glasses_model,v_add(right.at,rot(right.q,.[0.06,0.03,0.02])),right.q,mode); return; }
    if !a.gun || a.heal || (a.cough_left>0 && !a.gun) return;
    bow:=gun_bow(a.gun); hand:=ifx bow then left else right; model:=gun_models[a.gun];
    b:=thing_add(model,hand.at,hand.q,mode); gun_move(model,b,a,hand.at,hand.q);
    body_hands[id]=v_add(hand.at,rot(hand.q,model_socket(model,0)));
    if bow && a.loaded && !a.reloading thing_add(arrow_models[0],v_add(hand.at,rot(hand.q,.[0,0.02,0.05-0.45*a.arm])),hand.q,mode);
}
// Bolts, pumps, cylinders, magazines and strings. The bones of every gun are in the order of MOVING in .pack/bake_bodies.py.
B_TRIGGER :: 1; B_MAGAZINE :: 2; B_BOLT :: 3; B_PUMP :: 4; B_CYLINDER :: 5; B_LIMB_TOP :: 6; B_LIMB_BOTTOM :: 7; B_STRING :: 8;
gun_move :: (model:s16,bone:int,a:*Act,at:V3,q:Quat) {
    if bone<0 return; still:=axis_q(0,1); none:V3; n:=a.gun;
    swing :: (t:float)->float { if t<=0 || t>=1 return 0; return sin(t*3.141593); }
    if gun_bow(n) {
        pull:=ifx a.reloading then 0.0 else a.arm*0.42; bend:=pull*0.55;
        thing_bone(model,bone,B_STRING,at,q,.[0,0,-pull],still);
        thing_bone(model,bone,B_LIMB_TOP,at,q,none,axis_q(-bend,0)); thing_bone(model,bone,B_LIMB_BOTTOM,at,q,none,axis_q(bend,0)); return;
    }
    if gun_blade(n) return;
    back:float;
    if a.shots && a.since<6 && n!=GUN_MAGNUM && n!=GUN_SG && n!=GUN_HUNT back=swing(a.since/6);
    if a.shots && n==GUN_HUNT back=swing((a.since-30)/70);
    if a.shots && n==GUN_SG thing_bone(model,bone,B_PUMP,at,q,.[0,0,-0.085*swing((a.since-10)/28)],still);
    if back>0 thing_bone(model,bone,B_BOLT,at,q,.[0,0,-0.05*back],still);
    if a.shots && n==GUN_MAGNUM && a.since<12 thing_bone(model,bone,B_CYLINDER,at,q,none,axis_q(1.0472*clamp(a.since/12,0,1),2));
    if a.reloading && n!=GUN_SG && n!=GUN_MAGNUM {
        t:=a.reload/max(cast(float)a.reload_length,1); long:=n==GUN_AR || n==GUN_AK47; out:=ifx long then clamp((t-0.07)/0.08,0,1)*(1-clamp((t-0.37)/0.2,0,1)) else clamp((t-0.12)/0.08,0,1)*(1-clamp((t-0.38)/0.11,0,1));
        if out>0 thing_bone(model,bone,B_MAGAZINE,at,q,.[0,-0.6*out*out,0],still);
    }
    if a.since<5 && a.shots thing_bone(model,bone,B_TRIGGER,at,q,none,axis_q(0.3,0));
}
chute_draw :: (at:V3,turn:Quat,ticks:float,mode:Body_Mode) {
    rig:=*body_rigs[body_models[chute_model].rig]; n:=cast(int)rig.count; b:=bones_take(n); if b<0 return;
    hang:=v_add(at,rot(turn,.[0,1.34,-0.08])); open:=*body_moves[0]; t:=ticks/60; c:=open; if t>=open.seconds { c=*body_moves[1]; t=fmod(t-open.seconds,c.seconds); }
    f:=min(t*30,cast(float)(c.frames-1)); i:=cast(int)f; j:=min(i+1,cast(int)c.frames-1); f-=cast(float)i;
    for k:0..n-1 { x:=*chute_joints[(cast(int)c.first+i)*n+k]; y:=*chute_joints[(cast(int)c.first+j)*n+k]; bone_set(b+k,cast(int)rig.first+k,.{v_add(hang,rot(turn,v_mix(x.at,y.at,f))),compose_q(turn,q_near(x.q,y.q,f))}); }
    body_add(chute_model,b,mode);
}

//
// One's own hands. The eye is the zero point of their clips.
//

Arm_Clip :: enum { IDLE; AIM; SPRINT; FIRE; }     // times four, for what is held
ARM_NAMES :: string.["idle_long","aim_long","sprint_long","fire_long","idle_pistol","aim_pistol","sprint_pistol","fire_pistol","idle_empty","aim_empty","sprint_empty","fire_empty",
    "idle_bow","aim_bow","sprint_bow","fire_bow","reload_rifle","reload_rifle_empty","reload_heavy","reload_heavy_empty","reload_pistol","reload_pistol_empty","reload_bolt","reload_bolt_empty",
    "shell_in","shell_close","bolt","pump","bow_draw","bow_loose","punch_l","punch_r","slash","throw","bandage","medkit","draw"];
Arm_Deed :: enum { RELOAD_RIFLE :: 16; RELOAD_HEAVY :: 18; RELOAD_PISTOL :: 20; RELOAD_BOLT :: 22; SHELL_IN :: 24; SHELL_CLOSE; BOLT; PUMP; BOW_DRAW; BOW_LOOSE; PUNCH_L; PUNCH_R; SLASH; THROW; BANDAGE; MEDKIT; DRAW; }
arm_clips: [37] s16;
Arms :: struct { hold:Layer; sway,sway_to,sway_speed:V3; sprint,bob,land:float; kick,kick_speed,twist,twist_speed,tilt:float; shots:u32; gun:u32; drawn:float; muzzle:V3; live:bool; }
arms: Arms;
arm_sample :: (clip:int,time:float,loop:bool,joint:int)->Pose_Joint {
    c:=*clips[clip]; t:=max(time,0); if loop && c.seconds>0 t=fmod(t,c.seconds);
    f:=min(t*CLIP_RATE,cast(float)(c.frames-1)); i:=cast(int)f; j:=min(i+1,cast(int)c.frames-1); f-=cast(float)i;
    a:=*arm_joints[(cast(int)c.first+i)*ARM_BONES+joint]; b:=*arm_joints[(cast(int)c.first+j)*ARM_BONES+joint];
    r:Pose_Joint; r.at=v_mix(a.at,b.at,f); r.q=q_near(a.q,b.q,f); return r;
}
joint_mix :: (a:Pose_Joint,b:Pose_Joint,f:float)->Pose_Joint { if f<=0 return a; if f>=1 return b; r:Pose_Joint; r.at=v_mix(a.at,b.at,f); r.q=q_near(a.q,b.q,f); return r; }
SIGHT_LINE :: float.[0, 0.162,0.131,0.156,0.118,0.162,0.110,0.110,0.110];      // over the grip of each gun
arms_draw :: (p:*Walker,a:*Act,f:*Fighter) {
    r:=*arms; dt:=min(delta,0.1); n:=a.gun; if !r.live { r.*=.{}; r.live=true; r.gun=n; r.drawn=1; r.shots=a.shots; }
    if r.gun!=n { r.gun=n; r.drawn=0; } r.drawn=min(1,r.drawn+dt/0.3);
    family:=2; if n && !gun_blade(n) { family=0; if gun_pistol(n) || n==GUN_MAGNUM family=1; if gun_bow(n) family=3; }
    running:=p.forward>5.4 && !p.prone && a.arm<=0 && !a.reloading && a.since>20 && !a.throwing && !a.ready_throw && !a.heal;
    want:=ifx running then 1.0 else 0.0; r.sprint+=(want-r.sprint)*min(1,dt*9);
    r.hold.time+=dt;
    // One thing at a time lies over that.
    deed:= -1; at:float;
    if a.throwing { deed=cast(int)Arm_Deed.THROW; at=a.throw_tick/60; }
    else if a.strike && a.punch>0 { d:=Arm_Deed.PUNCH_R; if a.strike%2 d=.PUNCH_L; if n && gun_blade(n) d=.SLASH; deed=cast(int)d; at=a.punch/60; }
    else if a.reloading && n && !gun_blade(n) {
        part:=a.reload/max(1,cast(float)a.reload_length); empty:=ifx a.stage==RELOAD_EMPTY then 1 else 0;
        if gun_bow(n) deed=cast(int)Arm_Deed.BOW_DRAW; else if n==GUN_SG deed=cast(int)(ifx a.stage==RELOAD_CLOSE then Arm_Deed.SHELL_CLOSE else .SHELL_IN);
        else if n==GUN_AR deed=cast(int)Arm_Deed.RELOAD_RIFLE+empty; else if n==GUN_AK47 deed=cast(int)Arm_Deed.RELOAD_HEAVY+empty; else if n==GUN_HUNT deed=cast(int)Arm_Deed.RELOAD_BOLT+empty; else deed=cast(int)Arm_Deed.RELOAD_PISTOL+empty;
        at=part*clips[arm_clips[deed]].seconds; if gun_bow(n) at*=0.35;
    }
    else if a.heal { deed=cast(int)(ifx a.heal==2 then Arm_Deed.MEDKIT else .BANDAGE); at=fmod(a.heal_tick/60,clips[arm_clips[deed]].seconds); }
    else if n==GUN_HUNT && a.shots && a.since<108 && a.since>10 { deed=cast(int)Arm_Deed.BOLT; at=(a.since-10)/60; }
    else if n==GUN_SG && a.shots && a.since<50 && a.since>5 { deed=cast(int)Arm_Deed.PUMP; at=(a.since-5)/60; }
    over:=0.0; if deed>=0 { long:=clips[arm_clips[deed]].seconds; over=clamp(min(at/0.12,(long-at)/0.12),0,1); if deed>=16 && deed<=25 && n==GUN_SG over=1; }
    // A shot pushes the gun, and it swings back past where it was
    if a.shots!=r.shots { if a.shots>r.shots && n && !gun_blade(n) && !gun_bow(n) { heavy:=ifx n==GUN_SG || n==GUN_HUNT || n==GUN_MAGNUM then 1.7 else 1.0; r.kick_speed+=27*heavy; r.twist_speed+=fx_roll(-9,9)*heavy; } r.shots=a.shots; }
    spring :: (x:*float,v:*float,stiff:float,damp:float,dt:float) { left:=dt; while left>0.0001 { step:=min(left,0.008); v.*+=(-stiff*x.*-damp*v.*)*step; x.*+=v.**step; left-=step; } }
    spring(*r.kick,*r.kick_speed,420,24,dt); spring(*r.twist,*r.twist_speed,300,16,dt); kick:=clamp(r.kick,-0.6,1.8);
    aim:=a.arm*a.arm*(3-2*a.arm)*(1-over*ifx n==GUN_SG || n==GUN_HUNT then 0.0 else 0.8);

    // The eye, and how the hands lag and swing behind it
    yaw:=camera.yaw-look_orbit; pitch:=camera.pitch-look_tilt; eye:V3=.[camera.position.x,camera.position.y,camera.position.z];
    speed:=sqrt(p.side*p.side+p.forward*p.forward); walking:=ifx p.y<=0 && speed>0.4 then 1.0 else 0.0;
    r.bob+=dt*(ifx speed>5.4 then 10.8 else ifx speed>3 then 9.0 else 6.6)*walking; quiet:=1-0.9*a.arm;
    r.sway_to=.[clamp(-mouse_last.x*1.2,-0.05,0.05),clamp(-mouse_last.y*1.2,-0.05,0.05),0]; for i:0..1 { off:=r.sway[i]-r.sway_to[i]; speed_:=r.sway_speed[i]; spring(*off,*speed_,110,13,dt); r.sway[i]=clamp(r.sway_to[i]+off,-0.09,0.09); r.sway_speed[i]=speed_; } r.tilt+=(clamp(-p.side*0.011,-0.05,0.05)+r.sway[0]*0.5-r.tilt)*min(1,dt*8);
    size:=walking*quiet*min(1,speed/4.3); breath:=sin(r.hold.time*1.6)*0.0022*quiet; bx:=sin(r.bob)*0.012*size; by:=(0.5*cos(r.bob*2)-0.5)*0.010*size+breath; r.land+=((clamp(p.vy*0.006,-0.05,0.04))-r.land)*min(1,dt*9);
    lower:=(1-r.drawn)*(1-r.drawn)*0.35;
    q:=compose_q(compose_q(axis_q(yaw+r.sway[0]*quiet,1),axis_q(pitch+r.sway[1]*quiet+kick*0.045*(1-0.55*a.arm)-lower+breath*1.5,0)),compose_q(axis_q((r.tilt+sin(r.bob)*0.012*size)*quiet+r.twist*0.03*(1-0.6*a.arm),2),Q_TURNED));
    shift:V3=.[bx,by-r.land*quiet-lower*0.3,-0.05*kick*(1-0.4*a.arm)]; base:=v_add(eye,rot(q,shift));

    rig:=*body_rigs[body_models[arms_models[0]].rig]; first:=bones_take(ARM_BONES); if first<0 return; grips:[2]Pose_Joint;
    fa:=family*4; time:=r.hold.time;
    // Aiming straightens the gun, so that one looks along its sights
    meet:=n && n<=CALIBERS && aim>0; lines:=SIGHT_LINE; seen:V3; straight:Quat; if meet { g:=arm_sample(arm_clips[fa+1],time,true,0); seen=v_add(g.at,rot(g.q,.[0,lines[n],0])); straight=.[-g.q[0],-g.q[1],-g.q[2],g.q[3]]; }
    for j:0..ARM_BONES-1 {
        x:=arm_sample(arm_clips[fa],time,true,j);
        if r.sprint>0.01 x=joint_mix(x,arm_sample(arm_clips[fa+2],time,true,j),r.sprint);
        if a.ready_throw x=joint_mix(x,arm_sample(arm_clips[cast(int)Arm_Deed.THROW],0.1,false,j),0.8);
        if aim>0 { y:=arm_sample(arm_clips[fa+1],time,true,j); if meet { y.at=rot(straight,v_add(y.at,seen,-1)); y.at[2]+=seen[2]; y.q=compose_q(straight,y.q); } x=joint_mix(x,y,aim); }
        if over>0 x=joint_mix(x,arm_sample(arm_clips[deed],at,false,j),over);
        w:Pose_Joint; w.at=v_add(base,rot(q,x.at)); w.q=compose_q(q,x.q); bone_set(first+j,cast(int)rig.first+j,w); if j<2 grips[j]=w;
    }
    sleeves:=SHIRT_TINTS; body_add(arms_models[0],first,.HAND); body_add(arms_models[1],first,.HAND,sleeves[(net_id*5)%8]); if net_id%3==0 body_add(arms_models[2],first,.HAND);
    held_draw(a,*grips[0],*grips[1],.HAND,net_id); r.muzzle=body_hands[net_id];
}

people_draw :: () {
    for *b:body_seen b.*=false;
    act:=ifx net_watch then view_act(net_id,*net_combat) else act_now();
    raised:=glasses_raised(); riding:=vehicle_seated(net_id);
    hands:=eyes_shown && !scope_shown && !raised && act.alive && !view_self.roll && !round_flying(net_id) && !act.emote && !(riding && (net_combat.holstered || !car_can_fire(net_vehicle.kind,vehicle_seat(net_id,net_vehicle))));
    if net_id && !net_waiting_eye() { person_draw(net_id,*view_self,*act,*net_combat,ifx eyes_shown || in_own_head() then Body_Mode.SHADOW else .NEAR); body_seen[net_id]=true; }
    if hands && net_id arms_draw(*view_self,*act,*net_combat); else arms.live=false;
    if net_id { person_heard(net_id,*act,*view_self,true); blood_drip(net_id,*net_combat,.[view_self.x,view_self.ground+view_self.y,view_self.z]); }
    for i:0..net_remote_count-1 {
        id:=net_remote_ids[i]; f:=*net_remote_combat[i]; p:=view_remote(i); dx:=p.x-camera.position.x; dz:=p.z-camera.position.z; d2:=dx*dx+dz*dz;
        if d2>SIGHT*SIGHT || (d2>40*40 && !seen_ball(p.x,p.z,4)) continue;
        a:=view_act(id,f); person_draw(id,*p,*a,f,ifx d2<90*90 then Body_Mode.NEAR else .FAR); body_seen[id]=true;
        person_heard(id,*a,*p,false); blood_drip(id,f,.[p.x,p.ground+p.y,p.z]);
    }
}
act_now :: ()->Act { a:=act_of(*net_combat,net_id); return act_mix(*act_before,*a,view_part); }
net_waiting_eye :: ()->bool { return false; }

// With a wall behind, the camera comes so close that one's own head would fill the picture
in_own_head :: ()->bool { dx:=camera.position.x-view_self.x; dz:=camera.position.z-view_self.z; return dx*dx+dz*dz<0.75*0.75 && !vehicle_seated(net_id); }
