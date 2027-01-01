//
// What the server tells, back into the variables of the rules
//

news_serial,news_broken,news_taken:u32;
news_door:[NET_DOORS]u32;
news_known:bool;            // something has been told already

client_news :: () {
    t:=*told; o:=*told_own[me];
    if !land_loaded || !t.tick return;
    fresh:=!news_known || t.serial!=news_serial;
    if fresh { // what went before is over, and makes no sound
        net_break_reset(); door_reset();
        for *n:news_door n.*=0;
        news_serial=t.serial; news_broken=t.break_count;
    }
    server_clock=t.tick; net_received_tick=t.tick;

    // What is broken. What has just broken also says how.
    for w:0..t.broken.count-1 { bits:=t.broken[w]; if !bits continue; for b:0..31 if (bits>>cast(u32)b)&1 {
        key:=cast(u32)(w*32+b); if key>=NET_BREAK_CAP || net_breaks[key] continue;
        e:Break_Event; e.key=key; told_how:=false;
        for *r:t.breaks if r.serial && r.event.key==key && r.serial+64>t.break_count { e=r.event; told_how=true; break; }
        if !told_how { at:=broken_place(key); e.x=at[0]; e.y=at[1]; e.z=at[2]; }
        net_break_append(e);
    } }
    if fresh net_break_initial=net_break_count;

    for i:0..min(cast(int)t.door_count,NET_DOORS)-1 {
        r:=told_doors[i]; if !r.door.serial || news_door[i]==r.door.serial continue;
        news_door[i]=r.door.serial; door_set(r.door);
        late:=cast(int)(t.tick-r.tick); if fresh || late>90 late=90;
        slot:=net_door_slot[solid_panel_lookup[r.door.key]-1]; if !slot continue;
        d:=*net_doors[slot-1]; way:float=ifx d.open then 1 else -1; d.fraction=clamp(d.fraction+way*cast(float)late/(60*0.85),0,1);
        if r.door.serial>net_door_serial net_door_serial=r.door.serial;
    }

    field_taken=told_taken;
    net_names=t.names;
    net_drops=t.drops; net_drop_items=t.drop_items; net_drop_condition=t.drop_condition; net_bags=told_bags;
    supply_index();
    net_loot_items=t.loot_items; net_loot_events=t.loot_events; net_loot_count=t.loot_count;
    net_explosions=t.explosions; net_explosion_count=t.explosion_count;
    net_fragments=t.fragments; net_frag_count=min(t.frag_count,64);
    net_sounds=t.sounds; net_sound_count=t.sound_count;
    net_rounds=t.rounds; net_round_rows=t.round_rows;
    if fresh { net_loot_initial=t.loot_count; net_explosion_initial=t.explosion_count; net_sound_initial=t.sound_count; }

    net_watch=o.watching;
    if net_watch && net_id!=o.id net_watch_turn+=1;
    net_id=o.id; net_own_id=o.own; net_waiting=o.waiting;
    net_match=t.match; net_round=t.round; field_shuffle(net_round.loot);
    if o.fleet.count<=NET_CARS { net_cars_authority=o.fleet; fleet_apply(*o.fleet); }
    if net_id { vehicle_select(net_id); net_cargo.*=o.cargo; }
    net_combat=o.fighter; net_player=o.player; net_player_authority=o.player; if !net_watch net_own_life=net_combat.life;

    net_remote_count=0;
    for *b:entities {
        if cast(u32)it_index+1==net_id { net_round_players[it_index]=o.round; continue; }
        if !set_has(*t.present,it_index) { net_round_players[it_index]=.{}; continue; }
        if !b.active continue;
        net_remote_ids[net_remote_count]=cast(u32)it_index+1;
        net_remote_combat[net_remote_count]=b.fighter;
        net_remotes[net_remote_count]=b.player;
        net_round_players[it_index]=b.round;
        net_remote_count+=1;
    }
    net_connected=true; news_known=true;
    // From here on the engine plays the ticks again that the server did not know.
}
broken_place :: (key:u32)->V3 {
    if key<PLACES { p:=*places[key]; return .[p.x,p.y,p.z]; }
    return solid_panels[key-PLACES].base;
}
net_own_id:u32;
net_waiting:bool;
net_seq:u32;

player_move :: (player:*Person,input:*Wish) {
    if player!=*players[me] || !news_known return;
    fresh:=input_fresh; input_fresh=false;
    if !net_watch {
        // The picture lies between the last two ticks.
        act_before=act_of(*net_combat,net_id); view_before=net_player; view_car_before=net_vehicle.*;
        i:=net_seq%NET_WINDOW; net_seq+=1;
        net_history[i]=net_decode(input.move); net_extra[i]=input.move.buttons; net_items[i]=input.move.item;
        bag_fresh=fresh; net_predict(cast(int)i); bag_fresh=false;
    }
    if fresh { controls_after(); tick_after(); }
}
