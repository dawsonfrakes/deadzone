// Emotes, from game/emotes.lua. A command asks for a catalog entry. Only the
// simulation chooses its variant and advances the one-based 60 Hz clock.
// Negative numbers are crouched.
EMOTE_OP :: 11;     // Loot_Command.op. item is the entry, or 0 to stop
EMOTE_ATV :: 104;   // belongs to the seat
EMOTE_ATV_TICKS :: 120;
EMOTE_SIT_ID :: 101;
EMOTE_STRUM :: 102; // a short stroke repeats in the first person
emote_available :: (p:*Walker,id:int,user:u32)->s32 {
    if vehicle_seated(user) {
        car,seat:=vehicle_ride(user);
        if car.kind==CAR_ATV && id==EMOTE_ATV return EMOTE_ATV;
        return 0;
    }
    if id<1 || id>EMOTES || id==EMOTE_ATV return 0;
    if p.crouch>0.5 { if emote_rows[id].low return cast(s32)-id; return 0; }
    return cast(s32)id;
}
emote_ticks :: (id:s32)->u32 {
    if id==EMOTE_ATV return EMOTE_ATV_TICKS;
    if id<0 return emote_rows[-id].low;
    r:=*emote_rows[id]; return cast(u32)r.body[0]+r.body[1]+r.body[2];
}
// How far the head has come down at a tick of Sit.
emote_sit :: (tick:float)->float {
    t:=(tick-1)/2; if t<0 t=0;
    i:=cast(int)t; if i>=EMOTE_SIT.count i=EMOTE_SIT.count-1;
    b:=EMOTE_SIT[0]; if i+1<EMOTE_SIT.count b=EMOTE_SIT[i+1];
    a:=EMOTE_SIT[i];
    return EMOTE_SIT[0]-(a+(b-a)*(t-cast(float)i));
}
// Before anything else a command does, as in simulation.lua.
emote_step :: (user:u32,p:*Walker,f:*Fighter,item:Loot_Command,m:Motion_Input,a:*Game_Actions,v:*Vehicle_Action) {
    asked:=item.op==EMOTE_OP;
    if !f.emote && !asked return;
    cancel:=(asked && !item.item) || a.bandage || a.kit || a.trigger || a.interact || a.aim || a.reload || a.slot || a.equip_frag ||
        v.interact || v.seat || item.op==9 || item.op==2 || item.op==7 || item.op==INSPECT_OP || item.op==GLASSES_OP || f.hp<=0 || f.throw_tick || f.reload_ticks || f.queue_reload ||
        p.prone || p.roll!=0 || p.stance_timer>0 || f.punch || p.takeoff || p.y!=0;
    if !vehicle_seated(user) cancel=cancel || m.side!=0 || m.forward!=0 || m.jump || m.prone || m.crouch || (p.crouch>0.5)!=(p.toggled || m.ctrl);
    if !cancel && asked {
        variant:=emote_available(p,cast(int)item.item,user);
        if variant { f.emote=variant; f.emote_tick=1; f.heal_ticks=0; f.inspect=0; return; }
    }
    id:=cast(int)f.emote; if id<0 id= -id;
    if cancel || !f.emote || f.emote_tick>=emote_ticks(f.emote) || emote_available(p,id,user)!=f.emote { f.emote=0; f.emote_tick=0; }
    else f.emote_tick+=1;
}
