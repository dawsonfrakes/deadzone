//
// Watching. Whoever is out, came too late or only wants to watch looks over somebody's shoulder, through their eyes, or
// flies about, unless a team of theirs still plays. The server says whose eyes these are: server/tell.jai.
//

Watch_View :: enum { BEHIND; EYES; FLYING; }
watch_view:   Watch_View;
fly_eye:    Vector3; fly_yaw,fly_pitch: float; // while flying
watch_turned: float;                                 // seconds since the mouse turned the view around somebody
WATCH_SLOW :: 14.0; WATCH_FAST :: 60.0;              // metres in a second

watch_can_fly  :: ()->bool { return set_has(*told_panel.roam,me); }
watch_flying :: ()->bool { return net_watch && watch_can_fly() && (watch_view==.FLYING || !net_id); }

// Once for each picture, instead of everything that moves a player
watch_frame :: () {
    if watch_view==.FLYING && !watch_can_fly() watch_view=.BEHIND;
    dx:= -mouse.moved.x; dy:= -mouse.moved.y; if pages_open() { dx=0; dy=0; }
    if !pages_open() && action_pressed(.CAMERA) {
        if watch_view==.BEHIND watch_view=.EYES; else if watch_view==.EYES && watch_can_fly() watch_view=.FLYING; else watch_view=.BEHIND;
        look_orbit=0; look_tilt=0; if watch_view==.FLYING { fly_eye=camera.position; fly_yaw=camera.yaw; fly_pitch=camera.pitch; } ui_play(.TAB);
    }
    if watch_flying() {
        look_orbit=0; look_tilt=0; fly_yaw+=dx; fly_pitch=clamp(fly_pitch+dy,-1.5,1.5);
        if fly_eye.x==0 && fly_eye.z==0 { fly_eye=.{FORT_AT.x,camera_floor(FORT_AT.x,FORT_AT.z)+25,FORT_AT.z}; fly_pitch= -0.4; }
        if !pages_open() {
            cp:=cos(fly_pitch); ahead:=Vector3.{-sin(fly_yaw)*cp,sin(fly_pitch),-cos(fly_yaw)*cp}; side:=Vector3.{cos(fly_yaw),0,-sin(fly_yaw)};
            go:=ahead*watch_ahead+side*watch_side; if action_down(.JUMP) go.y+=1; if action_down(.CROUCH) || action_down(.STEADY) go.y-=1;
            fly_eye+=go*((ifx action_down(.SPRINT) then WATCH_FAST else WATCH_SLOW)*min(delta,0.1));
        }
        fly_eye.x=clamp(fly_eye.x,-4200,4200); fly_eye.z=clamp(fly_eye.z,-4200,4200); fly_eye.y=clamp(fly_eye.y,camera_floor(fly_eye.x,fly_eye.z)+0.5,900);
        return;
    }
    if watch_view!=.BEHIND { look_orbit=0; look_tilt=0; return; }
    // Around them, and back behind them some time later
    if dx!=0 || dy!=0 watch_turned=0; else watch_turned+=delta;
    look_orbit+=dx; while look_orbit>3.141593 look_orbit-=6.283185; while look_orbit< -3.141593 look_orbit+=6.283185; look_tilt+=dy;
    if watch_turned>3 { f:=exp(-4*min(delta,0.1)); look_orbit*=f; look_tilt*=f; }
    look_tilt=clamp(look_tilt,-1.34-view_self.pitch,1.4-view_self.pitch);
}
watch_ahead,watch_side: float;         // of the last tick
FORT_AT :: Vector3.{-540,0,2430};
camera_floor :: (x:float,z:float)->float { return cast(float)round_terrain(x,z); }

// What a tick asks for
watch_input :: (input:*Wish,right:float,ahead:float) {
    watch_side=right; watch_ahead=ahead; input.free=watch_flying(); input.eye_x=cast(s16)(fly_eye.x*4); input.eye_y=cast(s16)(fly_eye.y*4); input.eye_z=cast(s16)(fly_eye.z*4); if pages_open() return;
    next:=action_struck[Action.FIRE]; back:=action_struck[Action.AIM]; if !watch_flying() && action_struck[Action.JUMP] next=true;
    if !(next || back) || !item_free() return;
    if watch_view==.FLYING && net_id { watch_view=.BEHIND; return; } // first back to whom one has left
    net_item.op=SPECTATE_OP; net_item.entry=ifx back then 1 else 0; look_orbit=0; look_tilt=0;
}
watch_draw :: () {
    if !net_watch return; ui_part(0.5,0); flying:=watch_flying(); who:="Flying over Rill County";
    if !flying { who=tprint("Watching %",person_name(net_id)); if net_round_players[net_id-1].kills who=tprint("%   % kills",who,net_round_players[net_id-1].kills); }
    w:=word_width(who,22)+40; card(-w*0.5,28,w,42,0.8); word(who,0,50,22,CREAM,0.5);
    line:=tprint("% next   % previous   % view   % match",key_for("FIRE"),key_for("AIM"),key_for("CAMERA"),key_for("PANEL"));
    if flying line=tprint("% up   % down   % fast   % back to somebody",key_for("JUMP"),key_for("CROUCH"),key_for("SPRINT"),key_for("FIRE"));
    w=word_width(line,16)+32; box(-w*0.5,72,w,28,faint(INK,0.6)); word(line,0,87,16,FADED,0.5);
    if net_waiting && net_round.phase>=ROUND_LIVE { late:="You are in from the next match on"; if set_has(*told_panel.watchers,me) late="You only watch"; word(late,0,116,16,ROAD,0.5); }
}
