//
// Keys and mouse into a command. The mouse turns the picture at once, and each tick sends what was asked for since the last one.
//

CLIENT_KEYS :: string.["MOVE_FORWARD","W","MOVE_BACK","S","MOVE_LEFT","A","MOVE_RIGHT","D","SPRINT","Shift","JUMP","Space","STEADY","Ctrl","CROUCH","C","PRONE","Z","FIRE","Mouse1","AIM","Mouse2","RELOAD","R","INSPECT","L","USE","F","BANDAGE","Q","MEDKIT","E","STANCE","H",
    "SLOT_1","1","SLOT_2","2","SLOT_3","3","HANDS","4","BINOCULARS","5","KEEP_GOING","G","HORN","J","IGNITION","K","CAMERA","T","FREE_LOOK","Alt","MAP","M","INVENTORY","Tab","HIDE_DISPLAY","O","EMOTE","Y","PANEL","P"];
Action :: enum { SPRINT; JUMP; STEADY; CROUCH; PRONE; FIRE; AIM; RELOAD; INSPECT; USE; BANDAGE; MEDKIT; STANCE; SLOT_1; SLOT_2; SLOT_3; HANDS; BINOCULARS; KEEP_GOING; HORN; IGNITION; CAMERA; FREE_LOOK; MAP; INVENTORY; HIDE_DISPLAY; EMOTE; PANEL; }
ACTIONS :: 28;
ACTION_NAMES :: string.["SPRINT","JUMP","STEADY","CROUCH","PRONE","FIRE","AIM","RELOAD","INSPECT","USE","BANDAGE","MEDKIT","STANCE","SLOT_1","SLOT_2","SLOT_3","HANDS","BINOCULARS","KEEP_GOING","HORN","IGNITION","CAMERA","FREE_LOOK","MAP","INVENTORY","HIDE_DISPLAY","EMOTE","PANEL"];
action_held:   [ACTIONS] bool;         // now
action_struck: [ACTIONS] bool;         // since the last tick
action_down    :: (a:Action)->bool { return action_held[a]; }
action_pressed :: (a:Action)->bool { return key_pressed(ACTION_NAMES[a]); }
action_label   :: (a:Action)->string { return key_for(ACTION_NAMES[a]); }

wish:       Motion_Input;              // the command in the making
mouse_last: Vector2;                   // for the sway of the hands
wheel_cells: int;                      // notches since the last tick
item_free :: ()->bool { return !net_item.op && !net_item.drop && !net_item.take; }

Auto_Run :: enum u8 { OFF; JOG; SPRINT; }
auto_run:    Auto_Run;
auto_cruise: u16;                      // the vehicle that holds its throttle
raised_slot: u32;                      // the weapon that the stance key keeps up
rising:      bool;                     // ahead is held through a drop from a sprint
control_seat: u32;
was_ahead,was_back: bool;
FREE_LOOK_YAW :: 2.478368;            // 142 degrees
hud_said: string; hud_said_until: float;
hud_say :: (text:string,seconds:float) { hud_said=text; hud_said_until=time+seconds; }

controls_reset :: () { look_orbit=0; look_tilt=0; auto_run=.OFF; auto_cruise=0; raised_slot=0; rising=false; control_seat=0; hud_said_until=0; net_item=.{}; }
free_looking :: ()->bool { return !vehicle_seated(net_id) && (walk_abs(look_orbit)>0.01 || walk_abs(look_tilt)>0.01 || action_down(.FREE_LOOK)); }
// Letting go eases back to the unchanged heading.
free_look :: (dx:float,dy:float,held:bool,pitch:float,dt:float) {
    if held { look_orbit=car_range(look_orbit+dx,-FREE_LOOK_YAW,FREE_LOOK_YAW); look_tilt+=dy; }
    else { f:=exp(-18*dt); look_orbit*=f; look_tilt*=f; }
    look_tilt=car_range(look_tilt,-1.34-pitch,1.40-pitch);
}
pages_open :: ()->bool { return inv_open || map_open || panel_open || results_shown(); }

// Once for each picture
controls_frame :: () {
    for *h:action_held { h.*=key_down(ACTION_NAMES[it_index]); if key_pressed(ACTION_NAMES[it_index]) action_struck[it_index]=true; }
    if action_pressed(.HIDE_DISPLAY) hud_hidden=!hud_hidden;
    if panel_input() {} else if net_watch { inv_open=false; map_open=false; } else pages_input();
    free_mouse(pages_open());
    if net_watch { watch_frame(); return; }
    dx:= -mouse.moved.x; dy:= -mouse.moved.y; mouse_last=mouse.moved; if pages_open() { dx=0; dy=0; mouse_last=.{}; }
    else if !wheel_open && mouse.wheel!=0 wheel_cells+=ifx mouse.wheel>0 then -1 else 1;
    if wheel_input(-dx*400,-dy*400) { dx=0; dy=0; }
    if net_match.finished { look_orbit=0; look_tilt=0; return; }

    riding:=vehicle_seated(net_id); turn,lift:=view_look(*net_combat,net_player.zoom,wish.first_person || riding);
    if round_flying(net_id) { turn=CHUTE_LOOK; lift=CHUTE_LOOK; }
    x:=dx*turn; y:=dy*lift; looking:=action_down(.FREE_LOOK) && !riding;
    if !looking {
        wish.yaw+=x; wish.pitch=car_range(wish.pitch+y,-1.34,1.4);
        while wish.yaw>3.141593 wish.yaw-=6.283185; while wish.yaw< -3.141593 wish.yaw+=6.283185;
    }
    if riding { look_orbit=0; look_tilt=0; kept:Walker; seat:=vehicle_seat(net_id,net_vehicle); if seat { vehicle_look(*kept,net_vehicle,seat,wish); wish.yaw=kept.yaw; wish.pitch=kept.pitch; } }
    else free_look(x,y,looking,wish.pitch,min(delta,0.1));
}

// Movement keys, also behind an open panel
controls_move :: (m:*Motion_Input,right:float,ahead:float) {
    struck:=action_struck; m.side=right; m.forward=ahead; forward:=ahead>0; back:=ahead<0; f:=*net_combat; p:=*net_player;
    m.sprint=action_down(.SPRINT); m.ctrl=action_down(.STEADY) && (vehicle_seated(net_id) || f.fly);
    m.jump=struck[Action.JUMP]; m.prone=struck[Action.PRONE] && auto_run!=.SPRINT; m.crouch=struck[Action.CROUCH];
    net_vehicle_input.handbrake=action_down(.JUMP);
    seat:=cast(u32)vehicle_seat(net_id,net_vehicle); alive:=f.hp>0;
    if seat!=control_seat { control_seat=seat; auto_cruise=0; }
    if (forward && !was_ahead) || (back && !was_back) { auto_run=.OFF; auto_cruise=0; }
    was_ahead=forward; was_back=back;
    if struck[Action.JUMP] || struck[Action.IGNITION] || struck[Action.USE] auto_cruise=0;
    if struck[Action.PRONE] && !p.prone && m.sprint && forward rising=true;
    if struck[Action.KEEP_GOING] && alive {
        if seat==1 { if auto_cruise auto_cruise=0; else auto_cruise=net_vehicle.id; }
        else if !seat { if auto_run==.OFF auto_run=.SPRINT; else auto_run=.OFF; }
    }
    if seat || !alive || p.roll || m.forward<0 auto_run=.OFF;
    if auto_run==.SPRINT && !f.since && f.shots auto_run=.JOG; // a shot drops the sprint
    if seat!=1 || net_vehicle.id!=auto_cruise || !alive || m.forward<0 || action_down(.JUMP) || net_vehicle.tank<=0 || net_vehicle.engine_off auto_cruise=0;
    if auto_run!=.OFF || auto_cruise m.forward=1;
    if auto_run==.SPRINT m.sprint=true;
    // One sprint asks a prone runner to rise. Holding ahead keeps going.
    if auto_run!=.OFF && p.prone && m.sprint { auto_run=.OFF; rising=forward; }
    if rising { if m.forward<=0 || !forward || !alive || seat rising=false; else m.sprint=true; }
}
// Aim and trigger, after the keys are read
controls_hands :: (m:*Motion_Input) {
    f:=*net_combat; a:=*net_actions; armed:=!f.holstered && gun_number(f.slot)!=0;
    if action_struck[Action.STANCE] && f.hp>0 && armed { if raised_slot raised_slot=0; else raised_slot=f.slot; }
    if raised_slot && (f.hp<=0 || !armed || raised_slot!=f.slot || a.slot || net_item.op==9 || net_item.op==GLASSES_OP || m.sprint || a.interact || a.aim) raised_slot=0;
    if raised_slot a.aim=true;
    // Ctrl steadies the aim as Shift does. Lying down, Shift would get up or roll.
    if action_down(.STEADY) && f.aim && !vehicle_seated(net_id) && !(net_player.prone && (m.forward!=0 || m.side!=0)) m.sprint=true;
    m.orbit=0; m.tilt=0; if (a.interact || net_vehicle_input.interact) && !vehicle_seated(net_id) { m.orbit=look_orbit; m.tilt=look_tilt; }
    if free_looking() { a.trigger=false; if action_down(.FREE_LOOK) a.aim=false; }
}
// Goes on to the next of what the cells hold. Hands and binoculars are the last two.
controls_cycle :: (step:int) {
    f:=*net_combat; if vehicle_seat(net_id,net_vehicle)==1 || f.hp<=0 return;
    i:=cast(int)net_actions.slot; if net_item.op==9 i=4; if !i i=cast(int)f.switch_queue; if !i i=cast(int)cell_active(f);
    if net_item.op==GLASSES_OP i=5; else if i>4 i=ifx i==6 then 5 else 4;
    while true { i=(i-1+step+5)%5+1; if i>=4 || f.cells[i-1] break; }
    if net_item.op==9 || net_item.op==GLASSES_OP net_item.op=0;
    if i>=4 { net_actions.slot=0; if item_free() net_item.op=ifx i==5 then cast(u32)GLASSES_OP else 9; } else net_actions.slot=cast(u32)i;
}

input_fresh: bool;                     // the next player_move is not one again
// The keys to walk with. The engine has none of its own.
walk_keys :: (input:*Wish) {
    if key_down("MOVE_FORWARD") input.ahead+=1; if key_down("MOVE_BACK") input.ahead-=1;
    if key_down("MOVE_RIGHT") input.right+=1; if key_down("MOVE_LEFT") input.right-=1;
    input.ahead=clamp(input.ahead,-1,1); input.right=clamp(input.right,-1,1);
}
client_input :: (input:*Wish) {
    walk_keys(input);
    if !news_known return;
    m:=*wish; a:=*net_actions; v:=*net_vehicle_input; s:=*action_struck; f:=*net_combat;
    if net_watch { // the dead only choose whom they watch
        a.*=.{}; v.*=.{}; m.side=0; m.forward=0; m.sprint=false; m.ctrl=false; m.jump=false; m.prone=false; m.crouch=false;
        watch_input(input,input.right,input.ahead);
    } else {
        input.free=false;
        controls_move(m,input.right,input.ahead); free:=item_free() || net_item.op==9 || net_item.op==GLASSES_OP;
        if pages_open() { a.trigger=false; a.aim=false; v.horn=false; if f.hp<=0 || results_shown() { m.side=0; m.forward=0; m.jump=false; m.crouch=false; m.prone=false; } }
        else {
            if s.*[Action.CAMERA] m.first_person=!m.first_person;
            a.trigger=action_down(.FIRE) || s.*[Action.FIRE]; a.aim=action_down(.AIM); v.horn=action_down(.HORN);
            if s.*[Action.RELOAD] a.reload=true; if s.*[Action.BANDAGE] a.bandage=true; if s.*[Action.MEDKIT] a.kit=true;
            if s.*[Action.USE] { a.interact=true; v.interact=true; if f.hp<=0 a.respawn=true; }
            if s.*[Action.IGNITION] v.engine=true;
            if s.*[Action.INSPECT] { if vehicle_seat(net_id,net_vehicle)==1 v.siren=true; else if free net_item.op=INSPECT_OP; }
            for k:0..4 if s.*[cast(int)Action.SLOT_1+k] {
                if m.ctrl && vehicle_seated(net_id) v.seat=cast(u8)(k+1);
                else if k<=2 a.slot=cast(u32)(k+1);
                else if free net_item.op=ifx k==3 then cast(u32)9 else GLASSES_OP;
            }
            if wheel_cells controls_cycle(ifx wheel_cells>0 then 1 else -1);
            controls_hands(m);
        }
    }
    wheel_cells=0; for *x:action_struck x.*=false;
    if view_count && view_past>0 m.seen=cast(u32)(view_past*16+0.5);
    input.move=net_encode(m.*); input.move.item=net_item;
    input.move.buttons|=net_pack(a.*,v.*)|(((ifx net_watch then net_own_life else f.life)&255)<<23);
    input.yaw=m.yaw; input.pitch=m.pitch; net_item=.{}; input_fresh=true;

    a.*=.{}; v.interact=false; v.engine=false; v.siren=false; v.seat=0; m.jump=false; m.prone=false; m.crouch=false;
}
// Runs for the newest tick, after it was predicted
controls_after :: () {
    wish.pitch=min(wish.pitch+net_rise,1.4); net_rise=0;
    round_after(*wish);
    if vehicle_seated(net_id) { wish.yaw=net_player.yaw; wish.pitch=net_player.pitch; }
}
