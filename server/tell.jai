//
// The server: who has which place in the match, its ticks, and what it tells about them
//

seats:[NET_SLOTS]u32;       // by `who`: the place in the match, 0 while waiting for the next

player_seat :: (peer:*Net_Peer,who:int,team:u32=0)->bool {
    k:=peer-server_peers.data;
    peer.*=.{}; server_sessions+=1; peer.session=server_sessions; peer.who=who;
    inventory_spawn(*peer.fighter);
    peer.fighter.seed=chance()%2147483646+1;
    server_steps[k]=.{};
    net_patch=server_patch(k);
    peer.player=net_spawn(k);
    if who>=0 copy_string(net_names[k],text_of(players[who].name));
    round_join(peer,cast(u32)k+1,team);
    return true;
}
server_load :: () {
    hooks_open();
    if !land_open() || !field_open() || !chassis_open() || !people_open() return;
    sky_open(); fleet_open();
    round_open(1,false,false);
}
player_joined :: (who:int) { seats[who]=0; panel_join(who); }
player_left :: (who:int) {
    if seats[who] && server_peers[seats[who]-1].who==who leave_game(*server_peers[seats[who]-1]);
    seats[who]=0; panel_admins[who]=false; watch_only[who]=false;
}
// Nobody comes into a match that has begun. They watch it until the next.
seats_give :: () {
    for who:0..NET_SLOTS-1 {
        if !players[who].connected || seats[who] || watch_only[who] || (net_round.phase>=ROUND_LIVE && !training_on) continue;
        bot_make_room();
        for *p:server_peers if !p.session { if player_seat(p,who) seats[who]=cast(u32)it_index+1; break; }
    }
}
// Some time after a match is over the next one begins with whoever is still here.
ROUND_REST :: 20*60;
seats_clear :: () {
    for *s:seats s.*=0;
    for *p:server_peers if p.session { bots[it_index].on=false; p.session=0; p.who=-1; for *net_names[it_index] it.*=0; }
    for *s:bot_searches s.bot=0;
    for *d:debug_dummy d.*=0;
    for *t:spectate_target t.*=0;
}
match_begin :: (size:u32,training:bool,freeplay:bool) { seats_clear(); round_open(size,training,freeplay); }

// The engine hands over one input for each tick of the player. They are carried out below, in the order of the match.
player_move :: (player:*Person,input:*Wish) {
    who:=player-players.data; watch_free[who]=input.free; if input.free watch_eye[who]=.{cast(float)input.eye_x/4,cast(float)input.eye_y/4,cast(float)input.eye_z/4};
    if !seats[who] { if input.move.item.op==SPECTATE_OP watch_step(who,ifx input.move.item.entry==1 then -1 else 1); return; }
    peer:=*server_peers[seats[who]-1]; m:=input.move;
    if !peer.session || peer.newest-peer.ack>=NET_WINDOW-1 return;
    if !net_valid(m) { yaw:=peer.player.yaw; pitch:=peer.player.pitch; m=.{}; m.yaw=yaw; m.pitch=pitch; m.buttons=(peer.fighter.life&255)<<23; }
    peer.newest+=1; k:=peer.newest%NET_WINDOW;
    peer.inputs[k]=net_decode(m); peer.actions[k]=m.buttons; peer.items[k]=m.item;
}
server_tick :: () {
    hooks_open();
    if !land_loaded return;
    server_clock+=1;
    door_tick(); debug_tick();
    if net_round.phase==ROUND_DONE && server_clock-round_since>=ROUND_REST { seats_clear(); round_reset(); }
    seats_give(); bots_fill(); round_begin(); bots_think();
    for *peer:server_peers {
        if !peer.session continue;
        id:=cast(u32)it_index+1;
        // Gas and bombs kill in round_begin. advance_world must still see that
        // death with no dead ticks, or it leaves no bag and is not counted.
        if !net_match.finished && (peer.fighter.hp>0 || peer.fighter.dead_ticks) {
            was:=peer.fighter.hp; fighter_clock(*peer.fighter); cut:=bleed_from[it_index];
            if was>0 round_harm(id,cut.owner,was-peer.fighter.hp);
            if was>0 && peer.fighter.hp<=0 { round_credit(id,cut.owner,cut.cause); } // bled out
        }
        if peer.ack!=peer.newest {
            ticks:=round_late(peer,id); flying:=round_flying(id);
            while peer.ack!=peer.newest { take_command(peer,id); ticks-=1; }
            if flying && round_flying(id) for 1..ticks round_coast(peer,id); // some are still on their way
            peer.idle=0;
        } else {
            // Two ticks of grace, then neutral input. Gravity and stance timers continue.
            peer.idle+=1;
            if round_flying(id) && peer.idle<=COAST_TICKS round_coast(peer,id);
            else if peer.idle>2 {
                neutral:Motion_Input;
                neutral.yaw=peer.player.yaw;
                if !vehicle_seated(id) neutral.yaw-=peer.fighter.drift; neutral.pitch=peer.player.pitch;
                neutral.first_person=peer.player.first_person;
                round_bridge[id-1].ticks=0; // too long for a replay
                if !net_match.finished peer_command(peer,id,neutral,0);
            }
        }
    }
    if !net_match.finished {
        for *peer:server_peers if peer.session {
            walk_world=server_patch(it_index);
            skip10,seat:=vehicle_ride(cast(u32)it_index+1);
            walk_visit(walk_world,peer.player.x,peer.player.z,peer.player.ground+peer.player.y);
            sound_peer_tick(it_index,*peer.player,*peer.fighter,seat);
        }
        advance_world();
    }
    round_finish();
    if server_clock%3==0 hits_keep();
    tell_all();
}

// The true state, without what nobody else should know
tell_body :: (b:*Body,peer:*Net_Peer,round:*Round_Player) {
    b.active=true; b.hidden=true; b.sight=SIGHT;
    p:=*peer.player; b.position=.{p.x,p.ground+p.y,p.z};
    b.player=p.*; b.player.dx_error=0; b.player.dz_error=0;
    b.round=round.*;
    b.fighter=peer.fighter; f:=*b.fighter; s:=*f.stash;
    for *s.counts it.*=0;
    for *s.spare it.*=.{};
    s.stored_meds=0;
    for *f.reserve it.*=0;
    for *f.cooldown it.*=0;
    for *f.hurt it.*=.{};
    f.god=false; f.seed=0; f.bandages=0; f.kits=0; f.bleed_ticks=0; f.bleed_part=0; f.start_x=0; f.start_z=0; f.breath=0; f.notice=0;
    f.work_left=0; f.work_recipe=0; f.work_count=0; f.work_item=0; f.work_entry=0; f.work_from=0;
}
tell_all :: () {
    t:=*told;
    t.tick=server_clock; t.serial=round_serial; t.match=net_match; t.round=round_public(); t.names=net_names;
    t.present=.{};
    for *peer:server_peers {
        b:=*entities[it_index];
        if !peer.session { if b.active b.*=.{}; continue; }
        set_add(*t.present,it_index);
        tell_body(b,peer,*net_round_players[it_index]);
    }
    t.drops=net_drops; t.drop_items=net_drop_items; t.drop_condition=net_drop_condition;
    t.loot_items=net_loot_items; t.loot_events=net_loot_events; t.loot_count=net_loot_count;
    t.explosions=net_explosions; t.explosion_count=net_explosion_count;
    t.fragments=net_fragments; t.frag_count=net_frag_count;
    t.sounds=net_sounds; t.sound_count=net_sound_count;
    t.rounds=net_rounds; t.round_rows=net_round_rows;
    told_bags=net_bags; told_taken=field_taken;
    tell_breaks(); tell_doors();
    tell_panel();
    for who:0..NET_SLOTS-1 if players[who].connected tell_own(who);
}
tell_serial,tell_broken,tell_door:u32;
tell_breaks :: () {
    t:=*told;
    if tell_serial!=round_serial || tell_broken>net_break_count { for *w:t.broken w.*=0; tell_serial=round_serial; tell_broken=0; }
    while tell_broken<net_break_count {
        e:=*net_break_events[tell_broken]; tell_broken+=1;
        t.broken[e.key>>5]|=cast(u32)1<<(e.key&31);
        t.breaks[tell_broken%64]=.{e.*,tell_broken};
    }
    t.break_count=tell_broken;
}
tell_doors :: () {
    told.door_count=cast(u32)net_door_count;
    if tell_door==net_door_serial return;
    for i:0..net_door_count-1 if net_doors[i].serial!=told_doors[i].door.serial || net_doors[i].key!=told_doors[i].door.key told_doors[i]=.{net_doors[i],server_clock};
    tell_door=net_door_serial;
}
tell_own :: (who:int) {
    o:=*told_own[who]; id:=seats[who]; o.own=id; o.waiting=!id; seen:=id; o.watching=false;
    if id { t:=spectated(id); if t { seen=t; o.watching=true; } }
    else {
        o.watching=true; if !spectate_lives(watch_at[who]) watch_step(who,1); seen=watch_at[who];
    }
    free:=o.watching && watch_free[who] && watch_roams(who); if free { players[who].position=watch_eye[who]; fleet_batch(*o.fleet,watch_eye[who].x,watch_eye[who].z,0); }
    o.id=seen; if !seen return;
    peer:=*server_peers[seen-1]; o.player=peer.player; o.fighter=peer.fighter; o.round=net_round_players[seen-1];
    if !o.watching round_owner(seen,*o.player,*o.round);
    car:=vehicle_ride(seen); row:=0; if car row=cast(int)car.id;
    eye:=Vector3.{o.player.x,o.player.ground+o.player.y,o.player.z}; if free eye=watch_eye[who];
    fleet_batch(*o.fleet,eye.x,eye.z,row);
    if row o.cargo=fleet_cargo[row]; else o.cargo=.{};
    players[who].position=eye;
    players[who].yaw=o.player.yaw; players[who].pitch=o.player.pitch;
}
looks_from :: (who:int)->Vector3 { return players[who].position; }

// What whoever runs the server can ask for
solo :: () { if caller_runs() match_begin(1,false,false); } @Command @Everyone
duos :: () { if caller_runs() match_begin(2,false,false); } @Command @Everyone
threes :: () { if caller_runs() match_begin(3,false,false); } @Command @Everyone
training :: () { if caller_runs() match_begin(1,true,false); } @Command @Everyone
freeplay :: () { if caller_runs() match_begin(1,true,true); } @Command @Everyone
caller_runs :: ()->bool { if caller<0 || runs_server(caller) return true; reply("Only whoever runs the server can choose the kind of match"); return false; }
