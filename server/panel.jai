//
// What the panel asks for. Each button is a command, so all of it can be typed into the console as well, and on a server
// without a window too. There, `admin Ann` names the first admin.
//

panel_bots:u32=BOT_MOST;
panel_hand:bool=true;               // admins start the match. Without one it starts by itself
panel_go:bool;
panel_admins:[NET_SLOTS]bool;       // by `who`, kept with the player
watch_only:[NET_SLOTS]bool;
watch_at:[NET_SLOTS]u32;            // whom somebody without a place looks at
watch_free:[NET_SLOTS]bool; watch_eye:[NET_SLOTS]Vector3;
PANEL_COUNT :: 300;                 // ticks from START to the drop

is_admin :: (who:int)->bool { return who>=0 && who<NET_SLOTS && players[who].connected && (runs_server(who) || panel_admins[who]); }
may :: ()->bool { if caller<0 || is_admin(caller) return true; reply("Only an admin can do that\n"); return false; }
panel_early :: ()->bool { return net_round.active && !training_on && net_round.phase<ROUND_LIVE; }
panel_join :: (who:int) { panel_admins[who]=false; watch_only[who]=false; watch_at[who]=0; watch_free[who]=false; load_player(who,"admin",*panel_admins[who]); }

// True while the airfield waits for an admin
panel_waits :: ()->bool {
    if training_on || !panel_hand return false;
    some:=false; for who:0..NET_SLOTS-1 if is_admin(who) { some=true; break; }
    if !some return false;
    if panel_go && !panel_ready() panel_go=false;
    return !panel_go;
}
panel_ready :: ()->bool { // somebody to play against, or bots on their way
    sides:=ifx net_round.size>1 then round_team_count() else round_alive();
    return sides>=2 || (bots_most && bot_players()<bot_wanted(people_here()));
}
// Whoever plays, and whoever only watches
people_here :: ()->int { n:=real_players(); for who:0..NET_SLOTS-1 if players[who].connected && !seats[who] n+=1; return n; }
people_watch :: ()->bool { for who:0..NET_SLOTS-1 if players[who].connected && !seats[who] return true; return false; }

// Solo, Duos, Threes, Training or FREEPLAY: 1 to 5
panel_kind :: (kind:int) {
    if !may() || kind<1 || kind>PANEL_FREEPLAY return; panel_go=false;
    match_begin(ifx kind<=3 then cast(u32)kind else 1,kind>3,kind==PANEL_FREEPLAY);
} @Command @Everyone
// How many bots the next match has
panel_bot_count :: (count:int) {
    if !may() return; panel_bots=cast(u32)clamp(count,0,BOT_MOST); if panel_early() bots_most=panel_bots;
} @Command @Everyone
// Starts the match, or stops the countdown
panel_start :: (go:=true) {
    if !may() || !panel_early() return;
    if go && !panel_ready() { if caller>=0 tell(caller,"Add bots or a second side first"); return; }
    panel_go=go;
} @Command @Everyone
// Whether the match waits for an admin
panel_by_hand :: (on:bool) { if may() { panel_hand=on; panel_go=false; } } @Command @Everyone
// Ends the match. Everybody goes back to the airfield for the next one
panel_again :: () { if !may() || training_on || net_round.phase<ROUND_LIVE return; panel_go=false; seats_clear(); round_reset(); } @Command @Everyone

// Puts somebody into the team of somebody else, or into one of their own
panel_team :: (who:int,with:=-1) {
    if who<0 || who>=NET_SLOTS || with>=NET_SLOTS || (who!=caller && !may()) return;
    id:=seats[who]; if !panel_early() || net_round.size<2 || !id return;
    c:=*net_round_players[id-1]; team:u32;
    if with>=0 {
        if with==who || !seats[with] return; team=net_round_players[seats[with]-1].team;
        if team==c.team return; if panel_team_size(team)>=cast(int)net_round.size { reply("That team is full\n"); return; }
    } else { c.team=0; team=round_free_team(); }
    c.team=team; c.color=round_choose_color(team,id); round_planned=0;
} @Command @Everyone
panel_team_size :: (team:u32)->int { n:=0; for c:net_round_players if server_peers[it_index].session && c.team==team n+=1; return n; }
// Everybody into teams at once: 0 all alone, 1 in order, 2 by chance
panel_teams :: (how:int) {
    if !may() || !panel_early() || net_round.size<2 return;
    ids:[NET_SLOTS]u32; n:=0; for *p:server_peers if p.session && !bots[it_index].on { ids[n]=cast(u32)it_index+1; n+=1; }
    if how==2 for < i:1..n-1 { k:=random_int(0,i); x:=ids[i]; ids[i]=ids[k]; ids[k]=x; }
    for i:0..n-1 net_round_players[ids[i]-1].team=0;
    team:u32; for i:0..n-1 {
        if how==0 || i%cast(int)net_round.size==0 team=round_free_team();
        c:=*net_round_players[ids[i]-1]; c.team=team; c.color=round_choose_color(team,ids[i]);
    }
    round_planned=0;
} @Command @Everyone

// Somebody only watches, or plays again. In a match that is on, it holds from the next one
panel_watch :: (who:int,on:=true) {
    if who<0 || who>=NET_SLOTS || !players[who].connected || (who!=caller && !may()) return;
    watch_only[who]=on; id:=seats[who]; if !on || !id || !(panel_early() || training_on) return;
    leave_game(*server_peers[id-1]); seats[who]=0;
} @Command @Everyone
// Names an admin, or takes it away from them. They stay one when they come back
panel_admin :: (who:int,on:=true) {
    if !may() || who<0 || who>=NET_SLOTS || !players[who].connected || runs_server(who) return;
    panel_admins[who]=on; save_player(who,"admin",panel_admins[who]); tell(who,ifx on then "You are an admin now" else "You are not an admin any more");
} @Command @Everyone
// The same by name: admin Ann
admin :: (name:string) {
    if !may() return;
    for *p:players if p.connected && text_of(p.name)==name { panel_admin(it_index); reply("% is an admin\n",name); return; }
    reply("Nobody here is called %\n",name);
} @Command @Everyone
panel_remove :: (who:int) {
    if !may() || who<0 || who>=NET_SLOTS || who==caller || runs_server(who) || !players[who].connected return; kick(who,"An admin removed you");
} @Command @Everyone

// Whoever has no place looks over the shoulder of somebody who lives
watch_step :: (who:int,way:int) {
    was:=cast(int)watch_at[who]-1; if was<0 was=ifx way>0 then NET_SLOTS-1 else 0;
    for i:1..NET_SLOTS { k:=((was+way*i)%NET_SLOTS+NET_SLOTS)%NET_SLOTS; if spectate_lives(cast(u32)k+1) { watch_at[who]=cast(u32)k+1; return; } }
    watch_at[who]=0;
}
// Flying about would show a team where the others are, so not before all of them are out
watch_roams :: (who:int)->bool {
    id:=seats[who]; if !id return true;
    return !training_on && net_round.phase>=ROUND_LIVE && server_peers[id-1].fighter.hp<=0 && !spectate_team(id);
}

tell_panel :: () {
    t:=*told_panel; t.kind=ifx free_on then cast(u32)PANEL_FREEPLAY else ifx training_on then cast(u32)PANEL_TRAINING else round_size;
    t.bots=panel_bots; waits:=panel_waits(); t.by_hand=false; t.going=panel_go; t.rest=0; if bots_alone t.rest=(BOTS_ALONE-bots_alone+59)/60;
    t.admins=.{}; t.watchers=.{}; t.roam=.{};
    for who:0..NET_SLOTS-1 {
        t.places[who]=0; if !players[who].connected continue;
        t.places[who]=cast(u8)seats[who]; if watch_only[who] set_add(*t.watchers,who); if watch_roams(who) set_add(*t.roam,who);
        if is_admin(who) { set_add(*t.admins,who); t.by_hand=panel_hand && !training_on; }
    }
}
