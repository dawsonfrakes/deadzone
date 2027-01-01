//
// The match as the server runs it
//

Net_Peer :: struct {
    session:u64;            // 0 is an empty place. Each player who comes gets another number
    who:int;                // of the engine, or -1 for a bot
    player:Walker;
    idle:u32;
    ack:u32;                // the last command that was carried out
    items:[NET_WINDOW]Loot_Command;
    inputs:[NET_WINDOW]Motion_Input;
    actions:[NET_WINDOW]u32;
    newest:u32;             // the last that came
    fighter:Fighter;
    fall_loss:float; fall_left,fall_life:u32; // a hard landing that has not hurt yet
}
server_peers:[NET_SLOTS]Net_Peer;
server_patches:[NET_SLOTS]Walk_Patch;
server_patch :: (i:int)->*Walk_Patch { return *server_patches[i]; }
server_sessions:u64;
command_seen:float64;       // the moment that the shooter saw
leave_game :: (peer:*Net_Peer) {
    id:=cast(u32)(peer-server_peers.data)+1;
    if training_on && peer.fighter.hp>0 { // leaving costs what dying costs
        net_patch=server_patch(cast(int)id-1); bag_drop(cast(int)id-1,*peer.player,*peer.fighter);
    }
    fleet_leave(id);
    round_leave(id);
    if net_round.phase<ROUND_LIVE || training_on { net_names[id-1][0]=0; net_tiers[id-1]=0; } // a match remembers who was in it
    peer.session=0; peer.who=-1; bots[id-1].on=false; debug_seen[id-1]=0;
}
resolve_round :: (r:*Flying_Round)->bool {
    dx,dy,dz:=advance_round(r);
    length:=cast(float)sqrt_fn(dx*dx+dy*dy+dz*dz); first:float=1; hit:*Net_Peer;
    // The drawn moment advances with the round, so a crossing target is led.
    shot_seen=0; if r.seen shot_seen=r.seen+cast(float64)(r.ticks-1); shot_car=r.car; defer { shot_seen=0; shot_car=0; } // nobody hits the car they fire from
    victim,region,t:=hit_nearest(r.owner,.[r.x,r.y,r.z],.[dx/length,dy/length,dz/length],length,length,0,shot_seen,r.car,true,false);
    if victim { hit=*server_peers[victim-1]; first=t/length; region=bot_region(r.owner,region); }
    if prop_trace(r,.[first*dx,first*dy,first*dz]) {
        if r.arrow==2 arrow_burst(.[r.x,r.y,r.z],r);
        return false;
    }
    r.x+=first*dx; r.y+=first*dy; r.z+=first*dz;
    r.distance+=first*cast(float)sqrt_fn(dx*dx+dy*dy+dz*dz);
    grounded:=r.y<=walk_ground(r.x,r.z,-10000);
    if grounded bullet_ground(r,.[r.x-first*dx,r.y-first*dy,r.z-first*dz],.[first*dx,first*dy,first*dz]);
    if grounded || (hit && r.arrow==2) {
        if r.arrow==2 arrow_burst(.[r.x,r.y,r.z],r);
        return false;
    }
    if hit {
        if net_round.active && net_round.phase!=ROUND_LIVE return false;
        before:=hit.fighter;
        fighter_hit(*hit.fighter,r.weapon,region,r.distance,r.arrow);
        hurt_from(*hit.fighter,-dx,-dz,before.hp-hit.fighter.hp);
        if hit.fighter.bleed bleed_from[hit-server_peers.data]=.{r.owner,round_weapon_cause[r.weapon-1]};
        hit_add(r,cast(u32)(hit-server_peers.data)+1,*before,*hit.fighter,region);
        if r.arrow==3 && hit.fighter.hp>0 { hit.fighter.fire_ticks=600; fire_from[hit-server_peers.data]=.{r.owner,round_weapon_cause[r.weapon-1]}; }
        if hit.fighter.hp<=0 { round_blame(cast(u32)(hit-server_peers.data)+1,r.owner,round_weapon_cause[r.weapon-1]); round_head[hit-server_peers.data]=region==2; }
        shooter:=*server_peers[r.owner-1];
        if hit.fighter.hp<=0 && shooter.session==r.session shooter.fighter.kills+=1;
        return false;
    }
    return cast(float)r.ticks<60*gun_specs[r.weapon-1].life;
}
advance_world :: () {
    chassis_clock();
    fire_clock(); frag_step();
    fleet_step();
    kept:=0;
    for i:0..flying_count-1 {
        shot:=flying[i].shot; last:=i+1==flying_count || shot!=flying[i+1].shot;
        r:=*flying[i]; from:V3=.[r.x,r.y,r.z]; speed:=cast(float)sqrt_fn(r.vx*r.vx+r.vy*r.vy+r.vz*r.vz);
        if resolve_round(r) {
            if kept!=i flying[kept]=flying[i];
            kept+=1;
        } else if net_round_rows-r.row<=net_rounds.count { // where it stopped, for the picture
            d:=prop_sub(.[r.x,r.y,r.z],from); part:=60*cast(float)sqrt_fn(prop_dot(d,d))/car_max(1,speed); if part>1 part=1;
            net_rounds[r.row%net_rounds.count].stop=cast(u16)(64*(cast(float)(r.ticks-1)+part));
        }
        if last && prop_hits_count prop_commit(r);
        if last shell_sounds(shot,kept>0 && flying[kept-1].shot==shot);
    }
    flying_count=kept;
    net_match.alive=0; survivor:u32;
    for *peer:server_peers if peer.session {
        if peer.fighter.hp>0 { net_match.alive+=1; survivor=cast(u32)it_index+1; }
        else if !peer.fighter.dead_ticks {
            peer.fighter.deaths+=1;
            net_patch=server_patch(it_index);
            bag_drop(it_index,*peer.player,*peer.fighter);
            fleet_leave(cast(u32)it_index+1);
            peer.fighter.dead_ticks=1;
        }
    }
    bag_burst();
    if !net_match.elimination || net_round.active return;
    if net_match.alive>=2 net_match.started=true;
    if net_match.started && net_match.alive<=1 {
        net_match.finished=true; net_match.winner=survivor;
    }
}
peer_command :: (peer:*Net_Peer,id:u32,m:Motion_Input,bits:u32,asked:Loot_Command=.{}) {
    f:=*peer.fighter; item:=asked;
    a,v:=net_unpack(bits);
    net_patch=server_patch(id-1); vehicle_select(id);
    if item.op==DEBUG_OP { debug_command(peer,id,item); item=.{}; }
    if item.op==SPECTATE_OP { spectate_next(id,item.entry==1); item=.{}; }
    if f.hp>0 && !vehicle_seated(id) && !round_flying(id) walk_visit(net_patch,peer.player.x,peer.player.z,peer.player.ground+peer.player.y);
    walk_body_count=0;
    for *other:server_peers
        if other.session && other!=peer && other.fighter.hp>0 && !vehicle_seated(cast(u32)it_index+1) walk_body_near(*peer.player,*other.player,vehicle_body_reach(id));
    if f.hp<=0 {
        // The tombstone tick itself is recorded as one. Allow a fresh
        // body only after two full seconds have elapsed in free play.
        if (net_match.elimination && !training_on) || f.dead_ticks<=120 || !(a.respawn || a.interact) return;
        life:=f.life+1;
        kills:=f.kills; deaths:=f.deaths; seed:=f.seed;
        inventory_spawn(f); f.seed=seed; f.life=life; f.kills=kills; f.deaths=deaths;
        if training_on training_deploy(peer,id); else peer.player=net_spawn(id-1);
        return;
    }
    motion:=m;
    if round_command(id,*peer.player,f,*motion,*a,*v) { ward_step(id,f,item); return; }
    round_ground_command(peer,id,motion,a,v,item);
}
round_ground_command :: (peer:*Net_Peer,id:u32,m:Motion_Input,wanted:Game_Actions,ride:Vehicle_Action,item:Loot_Command) {
    f:=*peer.fighter; a:=wanted; v:=ride;
    emote_step(id,*peer.player,f,item,m,*a,*v);
    inventory_step(id,*peer.player,f,item,m,*a,*v);
    if !vehicle_seated(id) && fighter_throw(f,*peer.player,a) {
        walk:=m; walk.prone=false; walk.yaw+=f.drift;
        net_step(*peer.player,walk);
        if f.throw_tick==THROW_RELEASE[f.throw_kind] frag_release(id,*peer.player,f.throw_kind);
        fall_settle(peer);
        return;
    }
    vehicle_fired=false;
    if vehicle_step(id,m,v,*peer.player,f,a) {
        if vehicle_seated(id) peer.fall_left=0;
        if vehicle_fired && (!net_match.elimination || net_match.started) {
            vehicle_aim(id,*shot_ray,*peer.player);
            car:=vehicle_ride(id); shoot(id,*shot_ray,f,peer.session,server_clock,command_seen,car.id);
        }
        return;
    }
    if a.interact && !(net_round.active && net_round.phase==ROUND_FORT) door_use(*peer.player,m);
    walk_impact=0;
    fired:=net_act(*peer.player,f,m,a);
    if fired && (!net_match.elimination || net_match.started)
        shoot(id,*shot_ray,f,peer.session,server_clock,command_seen);
    if f.melee_hit && (!net_match.elimination || net_match.started) && (!net_round.active || net_round.phase==ROUND_LIVE) strike_land(id,peer);
    if walk_impact< -12 && !round_soft_landing(id) {
        // Free fall at 16 m/s2 gives height = v2 / 32. The first 4.5 m is safe.
        loss:=cast(int)((walk_impact*walk_impact/32-4.5)*4+0.5);
        if loss>0 { peer.fall_loss=cast(float)loss; peer.fall_left=FALL_GRACE; peer.fall_life=f.life; }
    }
    fall_settle(peer);
}
// The owner asked that a landing right before getting into a car does not
// hurt. The damage waits this many ticks, and a seat cancels it.
FALL_GRACE :: 10;
fall_settle :: (peer:*Net_Peer) {
    if !peer.fall_left return;
    f:=*peer.fighter; peer.fall_left-=1;
    if f.hp<=0 || f.god || f.life!=peer.fall_life { peer.fall_left=0; return; }
    if peer.fall_left return;
    f.hp=car_max(0,f.hp-peer.fall_loss); hurt_fell(f,*peer.player,peer.fall_loss);
}
door_use :: (p:*Walker,m:Motion_Input) {
    look:=walk_glance(p,m);
    panel:=walk_door(*look);
    if panel<0 return;
    d:Door_State; d.key=solid_panels[panel].key;
    if net_door_slot[panel] d=net_doors[net_door_slot[panel]-1];
    d.open=!d.open;
    net_door_serial+=1; d.serial=net_door_serial;
    door_set(d);
}
// Who dies in a team match sees what a living teammate sees, four seconds later
// and until the team is out. Then, and in Solo, SPECTATE_OP from the results
// follows whoever killed them, a player or a bot, and later the one who killed
// that one. Every further SPECTATE_OP goes on to the next.
spectate_target:[NET_SLOTS]u32; spectate_wish:[NET_SLOTS]u64; // the session that asked
spectate_lives :: (k:u32)->bool { return k && server_peers[k-1].session!=0 && server_peers[k-1].fighter.hp>0; }
spectate_team :: (id:u32)->bool { c:=*net_round_players[id-1]; return net_round.size>1 && c.team && !c.team_place; }
spectate_next :: (id:u32,back:=false) {
    mates:=spectate_team(id); team:=net_round_players[id-1].team; was:=spectate_target[id-1]; spectate_target[id-1]=0;
    if !mates && spectate_wish[id-1]!=server_peers[id-1].session { spectate_wish[id-1]=server_peers[id-1].session; was=0; }
    if !mates && !spectate_lives(was) { // the killer, or whoever got that one
        k:=ifx was then net_round_players[was-1].killer else net_round_players[id-1].killer;
        for 1..NET_SLOTS { if !k break; if k!=id && spectate_lives(k) { spectate_target[id-1]=k; return; } k=net_round_players[k-1].killer; }
    }
    for 1..NET_SLOTS { k:=cast(u32)((cast(int)was+NET_SLOTS*2-1+ifx back then -it else it)%NET_SLOTS); if k!=id-1 && spectate_lives(k+1) && (!mates || net_round_players[k].team==team) { spectate_target[id-1]=k+1; return; } }
}
spectated :: (id:u32)->u32 {
    c:=*net_round_players[id-1]; mates:=spectate_team(id);
    if !net_round.active || training_on || net_round.phase!=ROUND_LIVE || !c.place || (mates && server_peers[id-1].fighter.dead_ticks<=240) || (!mates && spectate_wish[id-1]!=server_peers[id-1].session) { spectate_target[id-1]=0; return 0; }
    t:=spectate_target[id-1]; if !spectate_lives(t) || (mates && net_round_players[t-1].team!=c.team) spectate_next(id);
    return spectate_target[id-1];
}
spectate_any :: ()->bool { for *p:server_peers if p.session && !bots[it_index].on && spectate_target[it_index] return true; return false; }
take_command :: (peer:*Net_Peer,id:u32) {
    next:=peer.ack+1; k:=next%NET_WINDOW;
    // Acknowledge inputs buffered before respawn without using them
    // in the next life. Eight bits exceed the 90-command window.
    if !net_match.finished && ((peer.actions[k]>>23)&255)==(peer.fighter.life&255) {
        // A shot may name a drawn moment. Never one that has not been sent,
        // nor more than a quarter of a second ago.
        seen:=cast(float64)peer.inputs[k].seen/16; if seen<1 || seen>cast(float64)server_clock seen=0;
        if seen && seen<cast(float64)server_clock-15 seen=cast(float64)server_clock-15;
        command_seen=seen; round_last[id-1]=peer.inputs[k]; peer_command(peer,id,peer.inputs[k],peer.actions[k],peer.items[k]); command_seen=0;
    }
    peer.ack=next;
}
