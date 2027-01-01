//
// Where the camera is and how much it magnifies
//

AIM_LOOK :: 0.627; THIRD_LOOK :: 0.78;
GLASSES_ZOOM :: 8.0; CHUTE_LOOK :: 0.25;       // under a canopy both axes slow down
view_base := 65.0;                             // degrees from top to bottom, 45 to 70
look_orbit,look_tilt: float;                   // free look, on foot
eyes_shown,scope_shown: bool;

view_focal :: (degrees:float,magnify:float)->float { return 2*atan2(tan(degrees*0.008726646),magnify); }
// Mouse steps relative to hip fire. Aiming divides the turn by the weapon's magnification. The camera behind the shoulder
// pitches less than it turns, except in a seat and through the scope.
view_look :: (f:*Fighter,aim:float,eyes:bool)->float,float {
    up:=aim; if !sight_has(f) up=0;
    zoom:float; if f.glasses zoom=GLASSES_ZOOM; else zoom=weapon_zoom(f); turn:=1+(AIM_LOOK/zoom-1)*up;
    lift:float=1; if !eyes && !(f.glasses && up>0) lift=THIRD_LOOK;
    if f.slot==5 lift+=(1-lift)*up;
    return turn,turn*lift;
}
scoped :: (f:*Fighter,zoom:float)->bool { return zoom>0.83 && f.hp>0 && !f.holstered && !f.frag_equipped && gun_number(f.slot)==GUN_HUNT; }
glasses_raised :: ()->bool { return net_combat.glasses && view_self.zoom>0 && net_combat.hp>0 && !vehicle_seated(net_id) && (!net_round.active || !net_round_players[net_id-1].place); }
vehicle_camera :: (p:*Walker,state:*Vehicle_Frame)->float,float,float {
    seat:=vehicle_seat(net_id,state); if !seat { wx,wy,wz:=walk_camera(p); return wx,wy,wz; }
    e:=vehicle_eye(state,seat); if p.first_person return e[0],e[1],e[2];
    reach:=cast(float)car_kinds[state.kind].camera;
    x:=reach*car_sin(p.yaw)*car_cos(p.pitch); y:= -reach*car_sin(p.pitch); z:=reach*car_cos(p.yaw)*car_cos(p.pitch);
    walk_visit(*net_client_patch,state.x,state.z,state.y); f:=walk_arm_clip(e[0],state.y+1.83,e[2],x,y,z);
    return e[0]+x*f,state.y+1.83+y*f,e[2]+z*f;
}
camera_place :: () {
    if watch_flying() { camera.position=fly_eye; camera.yaw=fly_yaw; camera.pitch=fly_pitch; camera.roll=0; camera.view=view_focal(clamp(view_base,45,70),1); scope_shown=false; eyes_shown=false; return; }
    if net_watch { first:=watch_view==.EYES; net_player.first_person=first; view_self.first_person=first; }
    p:=*view_self; f:=*net_combat; magnify:float=1;
    if f.glasses { if glasses_raised() magnify=GLASSES_ZOOM; } else if !f.holstered && !f.frag_equipped magnify+=(weapon_zoom(f)-1)*p.zoom;
    camera.view=view_focal(clamp(view_base,45,70),magnify);
    flying:=round_flying(net_id); riding:=vehicle_seated(net_id);
    walk_emoting=f.emote!=0 && f.hp>0; walk_sit=0; if walk_emoting && f.emote==EMOTE_SIT_ID walk_sit=0.75*clamp(cast(float)f.emote_tick/40,0,1);
    net_patch=*net_client_patch; walk_visit(net_patch,p.x,p.z,p.ground+p.y);
    x,y,z:=walk_camera(p,look_orbit,look_tilt); if riding x,y,z=vehicle_camera(p,*view_car);
    y+=view_ease(*view_eased,p,delta,!riding && !flying && f.hp>0);
    yaw:=p.yaw+p.kick_yaw+look_orbit; pitch:=p.pitch+p.kick_pitch+look_tilt;
    if flying && f.hp>0 {
        y=p.ground+p.y+1.61; x=p.x; z=p.z;
        if !p.first_person { cp:=cos(pitch); x+=7*sin(yaw)*cp; z+=7*cos(yaw)*cp; y+=0.99-7*sin(pitch); }
    }
    camera.position=.{x,y,z}; camera.yaw=yaw; camera.pitch=pitch; camera.roll=0;
    scope_shown=!flying && scoped(f,p.zoom);
    eyes_shown=walk_eyes(p) || scope_shown;
}
