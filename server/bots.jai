// Bots for Solo, Duos and Threes while few people play. Server only.
// A bot sits in an ordinary place and queues ordinary commands, so it walks,
// loots, drives, shoots, bleeds and dies by the same rules as anybody. It gets
// no snapshots and has no account. It uses the zone only once that is public.
BOT_MOST :: NET_SLOTS-1; BOT_DONE :: NET_SLOTS; // the owner wants every match full: 190 less the real players
BOT_ARRIVE :: 2;              // ticks between two
BOT_SPARES :: 2; // helmets a bot carries besides the one it wears
BOT_FRAGS :: 2;  // frag grenades it carries, and one of each other kind. It does not throw them
BOT_HEAD :: 10;  // rounds a bot fires at somebody before one of them can count for the head. The owner asked for it
BOT_BODY :: 180; // ticks the body of a dead one lies there. The owner asked for three seconds. Its loot bag stays
BOT_LEARN :: 15; // ticks between two decisions
// Microseconds of a tick for all bots, and of these for finding ways. A server
// that needs longer lets the rest look around, feel for the road and search for
// cover later, so that the match itself keeps its 60 ticks a second.
BOT_TIME :: 8000; BOT_SEARCH_TIME :: 2000;
bots_until:float64;
bot_hurried :: ()->bool { return stopwatch()>=bots_until; }
BOT_BARE :: 120; // ticks before a lost helmet is replaced. The owner asked for two seconds at least
BOT_SHARP :: 5; BOT_BEST :: -0.3; // one place in so many has a better shot than the others, down to this skill. By place, so they spread over the teams
bots_most,bot_changed:u32;
Bot_Goal :: enum u8 { NONE; LOOT; BAG; CAR; PLACE; }
Bot_Cover :: enum u8 { NONE; GO; STAY; PEEK; }
Bot_Manner :: enum u8 { FIGHT; STAY; HARMLESS; } // for FREEPLAY: stays where it is, or never looks for anybody
Bot :: struct {
    manner:Bot_Manner;
    bare_at:u32; on:bool; seed:u32; skill:float;     // 0 is a good shot, 1 the worst, below 0 one of the few better ones
    life:u32; yaw,pitch:float;          // where it looks, without the drift of its gun
    goal:Bot_Goal; goal_id,goal_entry:u32; x,y,z,near:float; goal_until:u32; urgent:bool;
    land_x,land_z:float; landing:bool; town:int; // town: one plus the town that it comes down in
    path:[BOT_PATH]V3; hop:[BOT_PATH]bool; path_count,path_at:int; waiting:bool; ask_after:u32;
    enemy,seen,known,fire_at,next_shot,burst,error_at,shots_base:u32; ex,ez,ey:float; // enemy, the last tick it was seen and since when
    err_yaw,err_pitch,to_yaw,to_pitch:float; strafe:float; strafe_until:u32;
    hp:float; hurt_at:u32; turn_yaw:float; turn_until:u32;
    door_at,act_after,heal_until,rest_until:u32;
    stuck_x,stuck_z:float; stuck_at,close_at:u32; stuck:int; free_until:u32; free_side:float; leap:bool;
    bad:[16]u32; bad_at:int; car_after:u32; car_tries,crashes:int; back_until:u32; car_turn,veer,room:float; veer_until:u32; crash_x,crash_z:float;
    tie:V3; tied:float; follow:bool; // a follower stays within this of its leader
    off:bool; off_y,off_yaw:float; off_until,high_at:u32; high_y:float; // getting down from a roof
    here_x,here_z:float; here_at:u32; // since when it has been in one place
    fence:int; fence_at:V3; fence_until,fence_after:u32; // one plus the key of what it shoots out of its way
    heard_after:u32;                 // no other shots before this
    cover:Bot_Cover; cover_ring:int; hide,peek:V3; cover_until,cover_after,cover_want:u32; // behind something in a fight, and where it came from
    wheels:bool; car_in,car_in_at:u32; // came down for a car. The one it drives, and since when
    dodge_until,deaf_until:u32; dodge_way:float; // out of the way of a car, and in which direction
    wait_until,wait_after:u32;       // a leader waits for its team, but not for ever
}
BOT_PATH :: 80;
bots:[NET_SLOTS]Bot;
bot_was:[NET_SLOTS]V3; bot_speed:[NET_SLOTS]V3; // everybody's last place and pace
bot_near:[512]u32;
Bot_Seen  :: struct { id:int; d:float; }
Bot_Noise :: struct { shots,at:u32; x,z:float; }
bot_noise:[NET_SLOTS]Bot_Noise; // where everybody last fired
BOT_EARS :: 220.0; // metres at which a shot draws a bot

bot_is :: (i:int)->bool { return bots[i].on; }
bot_roll :: (b:*Bot)->float { s:=b.seed; s^=s<<13; s^=s>>17; s^=s<<5; b.seed=s; return cast(float)(s>>8)/16777216; }
bot_pick :: (b:*Bot,n:int)->int { k:=cast(int)(bot_roll(b)*cast(float)n); return ifx k>=n then n-1 else k; }
bot_length :: (x:float,z:float)->float { return cast(float)sqrt_fn(x*x+z*z); }
bot_toward :: (dx:float,dz:float)->float { return cast(float)atan2_fn(-dx,-dz); } // forward is (-sin yaw,-cos yaw)
// Whoever is not a bot. Everything about who plays here counts these.
real_players :: ()->int { n:=0; for *p:server_peers if p.session && !bots[it_index].on n+=1; return n; }
bot_players :: ()->int { n:=0; for *p:server_peers if p.session && bots[it_index].on n+=1; return n; }
// 189 with one real player, then one less for each.
bot_wanted :: (real:int)->int { if real<1 return 0; n:=BOT_DONE-real; if n<0 n=0; return ifx n>cast(int)bots_most then cast(int)bots_most else n; }
round_needs :: ()->int { // players before the countdown runs
    n:=cast(int)round_minimum; if !bots_most return n;
    full:=real_players()+bot_wanted(people_here()); return ifx full>n then full else n;
}
BOT_NAMES :: string.["Miller","Dusty","Rook","Mason","Harper","Boone","Sierra","Knox","Quinn","Ranger","Colt","Wade","Piper","Tucker","Nova","Hank","Jesse","Raven","Doc","Cooper","Sage","Buck","Ivy","Flint","Skye","Otis","Remy","Gus","Lane","Birdie","Clay","Marlow","Jonah","Tess","Rusty","Echo",
    "Dallas","Maverick","Shelby","Carter","Hazel","Brody","Wyatt","June","Silas","Pepper","Axel","Marge","Virgil","Dixie","Hudson","Scout","Emmett","Ruby","Tank","Wesley","Opal","Jasper","Lefty","Nell","Ace","Mabel","Roscoe","Stella","Moose","Archer","Willa","Duke","Pearl","Sawyer","Fern","Bishop"];
bot_name :: (k:int,seed:u32) {
    names:=BOT_NAMES; at:=cast(int)(seed%cast(u32)names.count);
    for i:0..names.count*3-1 { // one that nobody else here has, with a number once all are taken. Accounts cannot have a bracket
        if i<names.count copy_string(net_names[k],tprint("[BOT] %",names[at])); else copy_string(net_names[k],tprint("[BOT] % %",names[at],1+i/names.count));
        same:=false; for *other:net_names if it_index!=k && server_peers[it_index].session && memcmp(other.data,net_names[k].data,24)==0 same=true;
        if !same return; at=(at+1)%names.count;
    }
}
bot_team :: ()->u32 { // beside other bots, never with a real player
    if net_round.size<2 return 0;
    for t:1..NET_SLOTS { n:=0; mixed:=false; for c:net_round_players if server_peers[it_index].session && c.team==cast(u32)t { n+=1; if !bots[it_index].on mixed=true; } if n && !mixed && n<cast(int)net_round.size return cast(u32)t; }
    return 0;
}
bot_skill :: (b:*Bot,k:int)->float { r:=bot_roll(b); return ifx k%BOT_SHARP==0 then cast(float)BOT_BEST*(0.35+0.65*r) else r; }
bot_join :: ()->bool {
    for *p:server_peers if !p.session {
        k:=it_index; b:=*bots[k]; b.*=.{}; team:=bot_team(); seed:=chance()|1;
        b.on=true; b.seed=seed; b.skill=bot_skill(b,k); b.life=0xffffffff;
        if !player_seat(p,-1,team) { b.on=false; return false; }
        bot_name(k,seed);
        return true;
    }
    return false;
}
// A dead one leaves its name behind, for whoever it killed or was killed by.
bot_drop :: (k:int,fallen:=false) { leave_game(*server_peers[k]); bots[k].on=false; if !fallen net_names[k][0]=0; for *s:bot_searches if s.bot==k+1 s.bot=0; }
// The one that goes first, from the last team. -1 for none.
bot_last :: ()->int { last:= -1; for b:bots if b.on && (last<0 || net_round_players[it_index].team>=net_round_players[last].team) last=it_index; return last; }
// A full lobby has no free place for a real player until a bot gives up its own.
bot_make_room :: () {
    if net_round.phase>=ROUND_LIVE || training_on return; for *p:server_peers if !p.session return;
    last:=bot_last(); if last>=0 bot_drop(last);
}
bots_clear :: () { round_finish(); for *p:server_peers if bots[it_index].on { if p.session bot_drop(it_index); bots[it_index].on=false; } }
// The owner wants no processor time spent on a match among bots alone. Whoever fell has this long to choose to
// watch it, and if nobody does, it ends.
BOTS_ALONE :: 30*60;
bots_alone:u32;
bots_stop :: () {
    if net_round.phase!=ROUND_LIVE || spectate_any() || people_watch() || !bot_players() { bots_alone=0; return; }
    for *p:server_peers if p.session && !bots[it_index].on && (p.fighter.hp>0 || !net_round_players[it_index].place || (net_round.size>1 && !net_round_players[it_index].team_place)) { bots_alone=0; return; }
    bots_alone+=1; if bots_alone<BOTS_ALONE && real_players() return; bots_alone=0;
    for *c:net_round_players if c.phase==ROUND_LIVE c.phase=ROUND_DONE;
    round_phase(ROUND_DONE,0); puts("Only bots were left");
    for *p:server_peers if p.session && bots[it_index].on bot_drop(it_index,true);
}
// Before the round looks at who is here. They come quickly, and one goes
// at once for each real player who comes. None leaves once a match has begun.
bots_fill :: () {
    if (!bots_most && !bot_players()) || training_on || !net_round.active return;
    real:=people_here(); have:=bot_players();
    if !real { if have { bots_clear(); if net_round.phase!=ROUND_QUEUE round_reset(); } return; }
    if net_round.phase>=ROUND_LIVE { bots_stop(); return; }
    want:=bot_wanted(real);
    if have<want && server_clock-bot_changed>=BOT_ARRIVE {
        bot_changed=server_clock; if !bot_join() { bots_most=cast(u32)have; puts("No more places for bots"); }
    } else for want..have-1 { last:=bot_last(); if last>=0 bot_drop(last); }
}

// ---- Finding a way. A few searches at a time, some steps of each per tick,
// over half metre squares with their floors. The controller's own walk_step says
// what can be walked, and closed doors count as open.
BOT_NODES :: 3000; BOT_SEARCHES :: 12; BOT_STEPS :: 14; BOT_WIDE :: 64; BOT_CELL :: 0.5;
BOT_HOP :: 1.1;  // metres, a little less than a jump clears
Bot_Node :: struct { x,z:s16; y,cost,rest:float; from,next:s16; done,hop:bool; }
Bot_Search :: struct {
    bot,count,heap_count,best,steps:int; x,z,tx,ty,tz,near,drop:float; down:bool; // any way down, the cheapest
    nodes:[BOT_NODES]Bot_Node; heap:[BOT_NODES*2]s16; first:[BOT_WIDE*BOT_WIDE]s16;
}
bot_searches:[BOT_SEARCHES]Bot_Search;
bot_rest :: (s:*Bot_Search,x:float,y:float,z:float)->float { if s.down return 0; return bot_length(x-s.tx,z-s.tz)+walk_abs(y-s.ty); }
bot_push :: (s:*Bot_Search,k:int) {
    if s.heap_count==s.heap.count return; i:=s.heap_count; s.heap_count+=1; v:=s.nodes[k].cost+s.nodes[k].rest;
    while i { up:=(i-1)/2; o:=*s.nodes[s.heap[up]]; if o.cost+o.rest<=v break; s.heap[i]=s.heap[up]; i=up; }
    s.heap[i]=cast(s16)k;
}
bot_pop :: (s:*Bot_Search)->int {
    top:=cast(int)s.heap[0]; s.heap_count-=1; k:=s.heap[s.heap_count]; v:=s.nodes[k].cost+s.nodes[k].rest; i:=0;
    while true { c:=2*i+1; if c>=s.heap_count break; a:=*s.nodes[s.heap[c]];
        if c+1<s.heap_count { b:=*s.nodes[s.heap[c+1]]; if b.cost+b.rest<a.cost+a.rest { c+=1; a=b; } }
        if a.cost+a.rest>=v break; s.heap[i]=s.heap[c]; i=c; }
    s.heap[i]=k; return top;
}
bot_ask :: (k:int)->bool {
    b:=*bots[k]; p:=*server_peers[k].player;
    for *s:bot_searches if !s.bot {
        s.bot=k+1; s.count=1; s.heap_count=0; s.best=0; s.steps=0; s.x=p.x; s.z=p.z; s.tx=b.x; s.ty=b.y; s.tz=b.z; s.near=b.near; s.drop=ifx b.stuck>2 then cast(float)11 else 4.3; s.down=b.off; if b.off s.drop=car_range(4.5+(server_peers[k].fighter.hp-25)/4,4.3,22); memset(s.first.data,0,size_of(type_of(s.first))); // a fall costs four health for each metre after 4.5
        n:=*s.nodes[0]; n.*=.{}; n.y=p.ground; n.rest=bot_rest(s,p.x,p.ground,p.z); s.first[BOT_WIDE/2*BOT_WIDE+BOT_WIDE/2]=1; bot_push(s,0); b.waiting=true; return true;
    }
    return false;
}
// A straight walk. How far it got, and the floor there.
bot_line :: (x:float,y:float,z:float,tx:float,tz:float,most:float)->float,float {
    dx:=tx-x; dz:=tz-z; long:=bot_length(dx,dz); if long<0.01 return 0,y; dx/=long; dz/=long; if long>most long=most;
    at:float; feet:=y; 
    while at<long { d:=car_min(0.3,long-at); a:=x+dx*at; b:=z+dz*at;
        walk_visit(walk_world,a,b,feet);
        r:=walk_step(a,b,dx*d,dz*d,feet,1.74,false,false); if !r.ok || r.floor_y<feet-1.5 break; feet=cast(float)r.floor_y; at+=d; }
    return at,feet;
}
bot_expand :: (s:*Bot_Search)->bool { // true when it is over
    b:=*bots[s.bot-1];
    for 1..BOT_STEPS {
        if !s.heap_count || s.count>BOT_NODES-9 return true;
        k:=bot_pop(s); n:=*s.nodes[k]; if n.done continue; n.done=true;
        x:=s.x+cast(float)n.x*BOT_CELL; z:=s.z+cast(float)n.z*BOT_CELL;
        if s.down { if n.y<s.nodes[0].y-2 { s.best=k; return true; } }
        else {
        if n.rest<s.nodes[s.best].rest s.best=k;
        if bot_length(x-s.tx,z-s.tz)<=s.near && walk_abs(n.y-s.ty)<1.3 { s.best=k; return true; }
        if n.cost>11 && n.rest<s.nodes[0].rest-9 { s.best=k; return true; } // far enough for now
        }
        for way:0..7 {
            ways:=[2]int.[.[1,0],.[-1,0],.[0,1],.[0,-1],.[1,1],.[1,-1],.[-1,1],.[-1,-1]]; gx:=cast(int)n.x+ways[way][0]; gz:=cast(int)n.z+ways[way][1];
            if gx< -31 || gx>31 || gz< -31 || gz>31 continue; a:=s.x+cast(float)gx*BOT_CELL; c:=s.z+cast(float)gz*BOT_CELL; walk_visit(walk_world,a,c,n.y);
            cost:=n.cost+cast(float)BOT_CELL*(ifx way>3 then cast(float)1.4142 else 1); cell:=(gz+BOT_WIDE/2)*BOT_WIDE+gx+BOT_WIDE/2;
            known:=false; at:=cast(int)s.first[cell]; while at { o:=*s.nodes[at-1]; if walk_abs(o.y-n.y)<0.6 && (o.done || o.cost<=cost+0.01) { known=true; break; } at=o.next; } if known continue;
            feet:=cast(float64)n.y; ok:=true; hop:=false; hx:=(a-x)*0.5; hz:=(c-z)*0.5;
            for half:0..1 { r:=walk_step(x+hx*cast(float)half,z+hz*cast(float)half,hx,hz,feet,1.74,false,false); if !r.ok || r.floor_y<feet-s.drop { ok=false; break; } feet=r.floor_y; }
            if !ok && way<4 { // over a fence or onto a ledge
                feet=n.y+BOT_HOP; ok=true; hop=true;
                for half:0..1 { r:=walk_step(x+hx*cast(float)half,z+hz*cast(float)half,hx,hz,feet,1.74,false,true); if !r.ok || r.floor_y<n.y-s.drop { ok=false; break; } if half feet=r.floor_y; }
            }
            if !ok continue; y:=cast(float)feet; place:= -1; if hop cost+=3; if y<n.y-1.5 cost+=2*(n.y-y); if y<n.y-4.5 cost+=2*(n.y-y-4.5);
            at=cast(int)s.first[cell]; while at { o:=*s.nodes[at-1]; if walk_abs(o.y-y)<1 { place=at-1; break; } at=o.next; }
            if place>=0 { o:=*s.nodes[place]; if o.done || o.cost<=cost continue; }
            else { place=s.count; s.count+=1; s.nodes[place]=.{x=cast(s16)gx,z=cast(s16)gz,next=s.first[cell]}; s.first[cell]=cast(s16)(place+1); }
            o:=*s.nodes[place]; o.y=y; o.hop=hop; o.cost=cost; o.from=cast(s16)(k+1); o.rest=bot_rest(s,a,y,c); bot_push(s,place);
        }
    }
    return false;
}
bot_finish :: (s:*Bot_Search) {
    b:=*bots[s.bot-1]; s.bot=0; b.waiting=false; b.path_count=0; b.path_at=0;
    if s.down { // no edge within reach: some way on over the roof, then look again
        if !s.best { far:float=2; for i:1..s.count-1 { o:=*s.nodes[i]; d:= -cast(float)o.x*BOT_CELL*car_sin(b.off_yaw)-cast(float)o.z*BOT_CELL*car_cos(b.off_yaw); if o.done && d>far { far=d; s.best=i; } } }
        if !s.best { b.ask_after=server_clock+20; b.off_yaw=6.283*bot_roll(b); return; }
    } else if b.stuck>1 && s.nodes[s.best].rest>s.near for 1..12 { k:=bot_pick(b,s.count); if s.nodes[k].cost>7 { s.best=k; s.nodes[k].rest=0; break; } } // round a dead end
    if !s.down && s.nodes[s.best].rest>s.nodes[0].rest-0.4 && s.nodes[0].rest>s.near { b.ask_after=server_clock+30; b.stuck+=1; return; }
    n:=0; k:=s.best+1; while k { n+=1; k=s.nodes[k-1].from; } skip:=n-BOT_PATH; k=s.best+1; i:=n-1;
    while k { o:=*s.nodes[k-1]; if i<BOT_PATH { b.path[i]=.[s.x+cast(float)o.x*BOT_CELL,o.y,s.z+cast(float)o.z*BOT_CELL]; b.hop[i]=o.hop; } i-=1; k=o.from; }
    if n>BOT_PATH n=BOT_PATH; kept:=1; from:=0; // cut the corners that a straight walk can cut
    while from<n-1 { to:=from+1; while to<n-1 && to<from+24 { a:=b.path[from]; c:=b.path[to+1]; far:=bot_length(c[0]-a[0],c[2]-a[2]); got,y:=bot_line(a[0],a[1],a[2],c[0],c[2],far); if got<far-0.02 || walk_abs(y-c[1])>0.5 break; to+=1; } b.path[kept]=b.path[to]; b.hop[kept]=to==from+1 && b.hop[to]; kept+=1; from=to; }
    b.path_count=kept; b.path_at=ifx kept>1 then 1 else 0;
}
bot_searching :: () {
    until:=stopwatch()+BOT_SEARCH_TIME/1000000.0; for turn:0..BOT_SEARCHES-1 {
        s:=*bot_searches[(cast(int)server_clock+turn)%BOT_SEARCHES]; if !s.bot continue; if turn && stopwatch()>=until break;
        k:=s.bot-1; p:=*server_peers[k]; if !p.session || p.fighter.hp<=0 || !bots[k].waiting || vehicle_seated(cast(u32)k+1) { bots[k].waiting=false; s.bot=0; continue; }
        net_patch=server_patch(k); walk_visit(net_patch,p.player.x,p.player.z,p.player.ground+p.player.y); walk_body_count=0; walk_ghosts=true; s.steps+=1;
        if bot_expand(s) || s.steps>150 bot_finish(s); walk_ghosts=false;
    }
}

// ---- What it wants.
bot_forget :: (b:*Bot) { b.goal=.NONE; b.fence=0; b.path_count=0; b.waiting=false; b.stuck=0; b.urgent=false; b.follow=false; b.car_tries=0; for *s:bot_searches if s.bot && *bots[s.bot-1]==b s.bot=0; }
bot_avoid :: (b:*Bot,id:u32) { b.bad[b.bad_at]=id; b.bad_at=(b.bad_at+1)%b.bad.count; }
bot_avoids :: (b:*Bot,id:u32)->bool { for b.bad if it==id return true; return false; }
bot_aim_for :: (b:*Bot,goal:Bot_Goal,id:u32,x:float,y:float,z:float,near:float,ticks:u32) { bot_forget(b); b.goal=goal; b.goal_id=id; b.x=x; b.y=y; b.z=z; b.near=near; b.goal_until=server_clock+ticks; b.stuck_at=server_clock; b.close_at=server_clock; }
bot_same_team :: (a:int,b:int)->bool { if free_on return bots[b].on || debug_dummy[b]!=0; return net_round.size>1 && net_round_players[a].team==net_round_players[b].team; }
bot_armed :: (f:*Fighter)->u32 { // the best cell to shoot from, 0 for none. The owner wants the AR first
    best:u32; most:=0; ranks:=int.[0,10,6,9,4,5,3,2,3];
    for item:f.cells { n:=gun_number(item); if !n || n>CALIBERS continue; if !cell_loaded(f,cast(u32)it_index+1) && !f.reserve[n-1] continue; if ranks[n]>most { most=ranks[n]; best=cast(u32)it_index+1; } }
    return best;
}
// The owner wants bots to make makeshift vests. One takes a roll of tape, the
// scrap of a helmet and the fabric of a military backpack. A bot without a vest
// picks up the tape and tears up a helmet and a backpack it does not need.
BOT_VEST :: 1; // its place in RECIPES
BOT_AR :: 260;  // what an AR is worth to one without. An AK is worth 90
bot_bare :: (f:*Fighter)->bool { if f.vest>0 return false; for f.stash.spare if it.item==14 || it.item==15 return false; return true; }
bot_tears :: (f:*Fighter,item:u32)->bool {
    if !bot_bare(f) return false;
    return (helmet(item) && f.helmet && inventory_count(f,27)<2) || (item==13 && f.stash.pack==2 && inventory_count(f,28)<4);
}
bot_crafts :: (f:*Fighter)->bool { return bot_bare(f) && craft_most(f,BOT_VEST)>0; }
// Where a gun off the ground goes: 0 for a free cell, or in place of the worst
// one when an AR turns up and all are taken.
bot_gun_cell :: (f:*Fighter,item:u32)->u32 {
    if item!=1 || cell_find(f,0) || cell_find(f,1) return 0; ranks:=int.[0,10,6,9,4,5,3,2,3]; worst:u32; least:=100;
    for f.cells { n:=gun_number(it); rank:=ifx n && n<=CALIBERS then ranks[n] else 0; if rank<least { least=rank; worst=cast(u32)it_index+1; } } return worst;
}
bot_worth :: (f:*Fighter,item:u32)->float {
    if bot_tears(f,item) return 60;
    v:float; free:=cell_find(f,0)!=0; armed:=bot_armed(f)!=0; n:=gun_number(item); ammo:=gun_caliber(item);
    if n && n<=CALIBERS { if !cell_find(f,item) && (free || bot_gun_cell(f,item)) v=ifx n==1 then cast(float)BOT_AR else ifx n==3 then cast(float)90 else ifx n==2 then cast(float)75 else 50; if !armed v*=1.6; }
    else if ammo { have:=f.reserve[ammo-1]; most:=3*gun_specs[ammo-1].box; if cell_find(f,cast(u32)gun_items[ammo-1]) && have<most v=70*(1-cast(float)have/cast(float)most)+20; }
    else if item=={
        case 11; #through; case 42; if !f.helmet v=90; else if f.stash.pack { spares:=0; for f.stash.spare if helmet(it.item) spares+=1; if spares<BOT_SPARES v=ifx spares then cast(float)48 else 65; } // for when this one breaks
        case 14; if f.vest<=0 v=75;
        case 15; if f.vest<=0 || f.stash.vest_kind==1 v=95;
        case 12; if !f.stash.pack v=60;
        case 13; if f.stash.pack<2 v=80;
        case 16; if armed && f.frags<BOT_FRAGS v=45;
        case 17; #through; case 18; #through; case 19; if armed && !inventory_count(f,item) v=30;
        case 21; if f.bandages<10 v=35;
        case 22; if f.kits<3 v=50;
        case 26; if bot_bare(f) && !inventory_count(f,26) v=55;
        case 27; if bot_bare(f) && inventory_count(f,27)<2 v=50;
        case 28; if bot_bare(f) && inventory_count(f,28)<4 v=50;
    }
    if v>0 && !inventory_fits(f,item,1) return 0; return v;
}
bot_inside :: (x:float,z:float,share:float)->bool { zone:=round_public_zone(); if !zone.known return true; dx:=cast(float64)x-zone.tx; dz:=cast(float64)z-zone.tz; r:=zone.tr*share; return dx*dx+dz*dz<=r*r; }
bot_find_loot :: (k:int,reach:float,least:float)->bool {
    b:=*bots[k]; p:=*server_peers[k].player; f:=*server_peers[k].fighter; best:float; at:= -1; kind:=Bot_Goal.LOOT; row:u32;
    better :: (b:*Bot,p:*Walker,f:*Fighter,d:*Frag_Drop,item:u32,reach:float,least:float,best:*float)->bool {
        if bot_avoids(b,d.id) || (b.tied && bot_length(d.x-b.tie[0],d.z-b.tie[2])>b.tied) return false; v:=bot_worth(f,item); dy:=walk_abs(d.y-p.ground); far:=bot_length(d.x-p.x,d.z-p.z);
        if v<least || far>=reach || dy>=9 return false; v/=8+far+4*dy; if v<=best.* return false; best.*=v; return true;
    }
    n:=field_query(p.x,p.z,reach,bot_near.data,bot_near.count);
    for j:0..n-1 { i:=cast(int)bot_near[j]; if better(b,p,f,*field_drops[i],field_items[i],reach,least,*best) at=i; }
    for *d:net_drops if d.id && walk_abs(d.x-p.x)<reach && walk_abs(d.z-p.z)<reach {
        i:=it_index; key:=net_drop_items[i];
        if key { if key!=SUPPLY_ITEM && better(b,p,f,d,key,reach,least,*best) { at=i; kind=.BAG; row=0; } }
        else for *e:net_bags if e.count && e.bag==d.id && better(b,p,f,d,e.item,reach,least,*best) { at=i; kind=.BAG; row=cast(u32)it_index+1; }
    }
    if at<0 return false;
    d:=ifx kind==.LOOT then *field_drops[at] else *net_drops[at];
    bot_aim_for(b,kind,d.id,d.x,d.y,d.z,1.3,60*45); b.goal_entry=row; return true;
}
bot_find_car :: (k:int,reach:float)->bool {
    b:=*bots[k]; if server_clock<b.car_after return false; p:=*server_peers[k].player; best:=reach; car:*Vehicle_Frame;
    for i:0..fleet_count-1 { c:=*net_vehicles[fleet_ids[i]]; if c.damage>50000 || c.tank<1500 || c.air==2 || bot_avoids(b,1000000+cast(u32)c.id) continue; d:=bot_length(c.x-p.x,c.z-p.z); if d>=best || walk_abs(c.y-p.ground)>8 continue;
        used:=false; for c.occupants if it used=true; if used continue; best=d; car=c; }
    if !car return false; side:=cast(float)car_kinds[car.kind].width+0.75; if bot_roll(b)<0.3 side= -side;
    x,y,z:=vehicle_offset(car,side,0,0.1); bot_aim_for(b,.CAR,cast(u32)car.id,x,car.y,z,0.55,60*40); return true;
}
// Squads. The first living one of a team leads. The others loot near it, come
// after it, ride with it and turn to whoever shoots at one of them.
BOT_LOOSE :: 28.0; BOT_BEHIND :: 16.0; // metres from the leader to look for loot, and to follow at
BOT_HELP :: 90.0;
bot_team_fight :: (k:int)->int { // a teammate close by who sees an enemy, or -1
    p:=*server_peers[k].player; if net_round.size<2 return -1;
    for *q:server_peers if it_index!=k && q.session && q.fighter.hp>0 && bots[it_index].on && bot_same_team(k,it_index) {
        o:=*bots[it_index]; if o.enemy && server_clock-o.seen<60 && server_peers[o.enemy-1].session && server_peers[o.enemy-1].fighter.hp>0 && bot_length(q.player.x-p.x,q.player.z-p.z)<BOT_HELP return it_index;
    }
    return -1;
}
bot_straggler :: (k:int,near:float)->bool { // somebody of the team on foot who can still catch up
    p:=*server_peers[k].player; if net_round.size<2 return false;
    for *q:server_peers if it_index!=k && q.session && q.fighter.hp>0 && bots[it_index].on && bot_same_team(k,it_index) && !vehicle_seated(cast(u32)it_index+1) {
        if round_flying(cast(u32)it_index+1) return true; d:=bot_length(q.player.x-p.x,q.player.z-p.z); if d>near && d<300 return true; }
    return false;
}
// True while a leader stands still for its team: twenty seconds at most, then none for thirty.
bot_waits :: (k:int,near:float)->bool {
    b:=*bots[k]; if !bot_straggler(k,near) { b.wait_until=0; return false; }
    if server_clock<b.wait_until return true; if server_clock<b.wait_after return false;
    if b.wait_until { b.wait_until=0; b.wait_after=server_clock+60*30; return false; }
    b.wait_until=server_clock+60*20; return true;
}
// Shots of others draw whoever has a gun and enough health, half of the time.
// A leader takes its team along. True when it goes there.
bot_drawn :: (k:int)->bool {
    b:=*bots[k]; f:=*server_peers[k].fighter; if server_clock<b.heard_after || f.hp<50 || !bot_armed(f) return false;
    p:=*server_peers[k].player; best:=BOT_EARS; found:= -1;
    for *n:bot_noise { if it_index==k || !n.at || n.at>server_clock || server_clock-n.at>180 || bot_same_team(k,it_index) continue; d:=bot_length(n.x-p.x,n.z-p.z); if d<best && d>15 && bot_inside(n.x,n.z,1) { best=d; found=it_index; } }
    if found<0 return false;
    b.heard_after=server_clock+60*15; if bot_roll(b)<0.5 return false;
    n:=*bot_noise[found]; x:=n.x+(bot_roll(b)-0.5)*24; z:=n.z+(bot_roll(b)-0.5)*24;
    bot_aim_for(b,.PLACE,0,x,cast(float)round_terrain(x,z),z,8,60*60); b.heard_after=server_clock+60*40; return true;
}
bot_room :: (c:*Vehicle_Frame)->bool { for s:0..car_kinds[c.kind].seat_count-1 if !c.occupants[s] return true; return false; }
// What a follower does before anything of its own. True when that is settled.
bot_follow :: (k:int,lead:int)->bool {
    b:=*bots[k]; p:=*server_peers[k].player; f:=*server_peers[k].fighter; q:=*server_peers[lead].player; d:=bot_length(q.x-p.x,q.z-p.z); o:=*bots[lead];
    c,seat:=vehicle_ride(cast(u32)lead+1);
    if seat && d<60 && walk_abs(c.speed)<2 && bot_room(c) && !bot_avoids(b,1000000+cast(u32)c.id) { // get in
        if b.goal==.CAR && b.goal_id==cast(u32)c.id return true; side:=cast(float)car_kinds[c.kind].width+0.75; if k&1 side= -side;
        x,skip8,z:=vehicle_offset(c,side,0,0.1); bot_aim_for(b,.CAR,cast(u32)c.id,x,c.y,z,0.55,60*20); return true;
    }
    if o.urgent && o.goal!=.NONE { // out of the gas, all the same way
        if b.follow && bot_length(b.x-o.x,b.z-o.z)<14 return true;
        bot_aim_for(b,.PLACE,0,o.x+(bot_roll(b)-0.5)*8,o.y,o.z+(bot_roll(b)-0.5)*8,4,60*120); b.follow=true; b.urgent=true; return true;
    }
    b.tie=.[q.x,q.ground,q.z]; b.tied=ifx bot_armed(f) then cast(float)BOT_LOOSE else BOT_LOOSE*2.5; if seat return false;
    far:=d>(ifx bot_armed(f) then cast(float)BOT_BEHIND else 45.0);
    if b.follow { if far && bot_length(b.x-q.x,b.z-q.z)<11 return true; if !far bot_forget(b); }
    if d>b.tied+8 || (far && b.goal==.NONE && !bot_find_loot(k,ifx bot_armed(f) then cast(float)20 else 40,ifx bot_armed(f) then cast(float)45 else 20)) {
        bot_aim_for(b,.PLACE,0,q.x+(bot_roll(b)-0.5)*9,q.ground,q.z+(bot_roll(b)-0.5)*9,3,60*40); b.follow=true; return true; }
    return false;
}
bot_leader :: (k:int)->int { for *q:server_peers if q.session && q.fighter.hp>0 && bots[it_index].on && bot_same_team(k,it_index) return it_index; return k; }
bot_decide :: (k:int) {
    b:=*bots[k]; peer:=*server_peers[k]; p:=*peer.player; f:=*peer.fighter; zone:=round_public_zone();
    if vehicle_seated(cast(u32)k+1) return; if free_on { free_decide(k); return; }
    lead:=bot_leader(k); if lead==k || round_flying(cast(u32)lead+1) { lead=k; b.tied=0; }
    if !b.urgent && bot_armed(f) { mate:=bot_team_fight(k); if mate>=0 { // go and help
        o:=*bots[mate]; q:=*server_peers[mate].player; if bot_length(q.x-p.x,q.z-p.z)>12 { if !b.follow || bot_length(b.x-q.x,b.z-q.z)>12 { bot_aim_for(b,.PLACE,0,q.x+(bot_roll(b)-0.5)*10,q.ground,q.z+(bot_roll(b)-0.5)*10,3,60*20); b.follow=true; } }
        else { bot_forget(b); b.turn_yaw=bot_toward(o.ex-p.x,o.ez-p.z); b.turn_until=server_clock+BOT_LEARN+1; } return; } }
    if b.wheels { // a car before anything else, a gun included
        if b.goal==.CAR && server_clock<=b.goal_until return;
        if b.car_tries<6 && bot_find_car(k,110) { b.urgent=true; return; }
        b.wheels=false;
    }
    if lead!=k && bot_follow(k,lead) return;
    // The gas first. It is a run of five metres a second.
    outside:float; if zone.known outside=cast(float)(sqrt_fn((p.x-zone.tx)*(p.x-zone.tx)+(p.z-zone.tz)*(p.z-zone.tz))-zone.tr*0.85);
    leave:=outside>0 && (!zone.waiting || zone.left<cast(float64)outside/4+50 || round_exposed(*zone,p.x,p.z));
    if leave && !b.urgent {
        if outside>140 && b.goal!=.CAR && bot_find_car(k,80) { b.urgent=true; return; }
        if b.goal!=.CAR || !b.urgent {
            dx:=p.x-cast(float)zone.tx; dz:=p.z-cast(float)zone.tz; d:=car_max(1,bot_length(dx,dz)); a:=bot_toward(dx,dz)+(bot_roll(b)-0.5)*1.2; r:=cast(float)zone.tr*(0.25+0.5*bot_roll(b));
            x:=cast(float)zone.tx-r*car_sin(a); z:=cast(float)zone.tz-r*car_cos(a); bot_aim_for(b,.PLACE,0,x,cast(float)round_terrain(x,z),z,4,60*300); b.urgent=true;
        }
        return;
    }
    if b.goal!=.NONE && server_clock>b.goal_until bot_forget(b);
    if b.goal==.LOOT { i:=cast(int)field_index[b.goal_id-200000]-1; if i<0 || !field_available(i) || bot_worth(f,field_items[i])<=0 bot_forget(b); }
    if b.goal==.BAG { gone:=true; for d:net_drops if d.id==b.goal_id gone=false; if b.goal_entry && (net_bags[b.goal_entry-1].bag!=b.goal_id || !net_bags[b.goal_entry-1].count) gone=true; if gone bot_forget(b); }
    if b.urgent && b.goal!=.NONE return;
    if bot_drawn(k) return;
    if (b.goal==.NONE || b.goal==.PLACE) && bot_find_loot(k,ifx !bot_armed(f) then cast(float)60 else ifx b.goal==.PLACE then cast(float)14 else 34,ifx b.goal==.PLACE then cast(float)45 else 20) return;
    if b.goal!=.NONE return;
    if server_clock<b.rest_until return;
    if lead!=k { b.rest_until=server_clock+60; b.turn_yaw=6.283*bot_roll(b); b.turn_until=server_clock+45; return; } // beside the leader and nothing to pick up. Look around
    if bot_waits(k,30) { b.rest_until=server_clock+40; return; }
    if zone.known && zone.tr<130 { // the end of a match. Hold a place and look around
        if bot_armed(f) && bot_roll(b)<0.6 { b.rest_until=server_clock+240+cast(u32)(400*bot_roll(b)); b.turn_yaw=6.283*bot_roll(b); b.turn_until=b.rest_until; return; }
        a:=6.283*bot_roll(b); r:=cast(float)zone.tr*0.7*bot_roll(b); x:=cast(float)zone.tx+r*car_cos(a); z:=cast(float)zone.tz+r*car_sin(a); bot_aim_for(b,.PLACE,0,x,cast(float)round_terrain(x,z),z,3,60*60); return;
    }
    // Somewhere else with loot, a gun while one of the team has none. By car when one stands close.
    short:=!bot_armed(f); for *q:server_peers if q.session && q.fighter.hp>0 && it_index!=k && bot_same_team(k,it_index) && !bot_armed(*q.fighter) short=true;
    for reach:float.[260,700] {
        n:=field_query(p.x,p.z,reach,bot_near.data,1); if !n continue;
        for 1..12 { a:=6.283*bot_roll(b); r:=reach*(0.25+0.75*bot_roll(b)); n=field_query(p.x+r*car_cos(a),p.z+r*car_sin(a),30,bot_near.data,24); if !n continue;
            d:=*field_drops[bot_near[bot_pick(b,n)]]; if short { gun,mark:=bot_land_pick(k,n); if mark>1 d=gun; else if it<10 continue; }
            if !bot_inside(d.x,d.z,0.85) || bot_length(d.x-p.x,d.z-p.z)<35 continue;
            if bot_length(d.x-p.x,d.z-p.z)>130 && bot_find_car(k,60) return;
            bot_aim_for(b,.PLACE,0,d.x,d.y,d.z,2,60*180); return; }
    }
    a:=6.283*bot_roll(b); x:=p.x+90*car_cos(a); z:=p.z+90*car_sin(a); if bot_inside(x,z,0.9) bot_aim_for(b,.PLACE,0,x,cast(float)round_terrain(x,z),z,4,60*60);
}

// ---- Eyes and guns.
bot_eye :: (p:*Walker)->V3 { return .[p.x,p.ground+p.y+1.6-0.5*p.crouch-1.15*p.flat,p.z]; }
bot_chest :: (i:int)->V3 { p:=*server_peers[i].player; if vehicle_seated(cast(u32)i+1) return .[p.x,p.ground+0.5,p.z]; return .[p.x,p.ground+p.y+1.05-0.4*p.crouch-0.85*p.flat,p.z]; }
bot_range :: (f:*Fighter)->float { c:=bot_armed(f); if !c return 0; n:=gun_number(f.cells[c-1]); if n==GUN_SG return 25; if gun_pistol(n) || n==GUN_MAGNUM return 55; return 150; }
BOT_LOOKS :: 6; // so many of the closest that it notices are looked for behind walls
bot_look :: (k:int) {
    b:=*bots[k]; peer:=*server_peers[k]; p:=*peer.player; eye:=bot_eye(p); reach:=car_max(30,bot_range(*peer.fighter));
    best:float; found:= -1; seen:[BOT_LOOKS]Bot_Seen; seen_count:=0; alert:=server_clock-b.hurt_at<180 && b.hurt_at;
    called:= -1; mate:=bot_team_fight(k); if mate>=0 && bot_roll(b)<0.4 called=cast(int)bots[mate].enemy-1; // the team points it out
    for *q:server_peers {
        if it_index==k || !q.session || q.fighter.hp<=0 || round_flying(cast(u32)it_index+1) || bot_same_team(k,it_index) continue;
        dx:=q.player.x-p.x; dz:=q.player.z-p.z; d:=bot_length(dx,dz); if d>reach || (seen_count==BOT_LOOKS && d>=seen[BOT_LOOKS-1].d) continue;
        mine:=b.enemy==cast(u32)it_index+1 && server_clock-b.seen<120;
        if !mine {
            fast:=bot_length(bot_speed[it_index][0],bot_speed[it_index][2]); hears:=d<ifx fast>0.06 then cast(float)14 else 4;
            if !hears && !alert && called!=it_index && walk_abs(vehicle_wrap(bot_toward(dx,dz)-b.yaw))>1.05 continue;
            if called==it_index hears=true;
            notice:=1.1-d/160-0.25*q.player.crouch-0.5*q.player.flat; if fast<0.02 notice-=0.2; if !hears && bot_roll(b)>notice*0.45 continue;
        }
        at:=seen_count; if at<BOT_LOOKS seen_count+=1; else at-=1; while at && seen[at-1].d>d { seen[at]=seen[at-1]; at-=1; } seen[at].id=it_index; seen[at].d=d;
    }
    for i:0..seen_count-1 { o:=seen[i].id; if !strike_clear(eye,bot_chest(o)) && !strike_clear(eye,bot_eye(*server_peers[o].player)) continue; best=seen[i].d; found=o; break; } // the closest first, since the rays are what looking costs
    if found<0 return;
    if b.enemy!=cast(u32)found+1 || server_clock-b.seen>150 { // it needs a moment, and its first shots go wide
        b.enemy=cast(u32)found+1; b.known=server_clock; b.fire_at=server_clock+cast(u32)(23+29*b.skill+17*bot_roll(b)); b.error_at=0; b.shots_base=peer.fighter.shots; b.burst=0; }
    b.seen=server_clock; at:=server_peers[found].player; b.ex=at.x; b.ez=at.z; b.ey=at.ground;
}
// A bot's hit on the head counts for the body until it has fired enough at this
// person, and then once.
bot_region :: (owner:u32,region:int)->int {
    if region!=2 || !owner || !bots[owner-1].on return region;
    b:=*bots[owner-1]; fired:=server_peers[owner-1].fighter.shots; if fired<b.shots_base b.shots_base=0;
    if fired-b.shots_base<=BOT_HEAD return 1; b.shots_base=fired; return 2;
}
bot_turn :: (b:*Bot,yaw:float,pitch:float,quick:float) {
    d:=vehicle_wrap(yaw-b.yaw); b.yaw=vehicle_wrap(b.yaw+car_range(d*0.22,-quick,quick)); b.pitch+=car_range((pitch-b.pitch)*0.22,-quick,quick);
}
bot_spread :: (b:*Bot)->float { return bot_roll(b)+bot_roll(b)+bot_roll(b)-1.5; } // a bell from -1.5 to 1.5, half a unit wide
bot_fight :: (k:int,m:*Motion_Input,a:*Game_Actions) {
    b:=*bots[k]; peer:=*server_peers[k]; p:=*peer.player; f:=*peer.fighter; e:=cast(int)b.enemy-1; eye:=bot_eye(p); at:=bot_chest(e); v:=bot_speed[e];
    d:=bot_length(at[0]-eye[0],at[2]-eye[2]); cell:=bot_armed(f); n:u32; if cell n=gun_number(f.cells[cell-1]); fresh:=server_clock-b.seen<20;
    if !fresh at=.[b.ex,b.ey+1.05,b.ez];
    if !cell { // bare hands: hit whoever is close and run at them, otherwise carry on
        bot_turn(b,bot_toward(at[0]-eye[0],at[2]-eye[2]),0,0.12); if d>1 { m.forward=1; m.sprint=d>4; }
        if d<1.7 && !f.punch && !f.held && server_clock%3==0 a.trigger=true; return;
    }
    spec:=*gun_specs[n-1]; t:=d/car_max(40,spec.speed0); drop:=spec.gravity*t*t;
    if fresh && spec.speed0>0 { lead:=60*t*0.85; if b.skill<0 lead-=4*b.skill; for *x:at x.*+=v[it_index]*lead; at[1]+=drop; } // its aim trails a runner by some ticks. A better one makes up for part of that
    if server_clock>=b.error_at { // the point of aim wanders around the chest
        known:=cast(float)(server_clock-b.known)/60; wide:=(0.0052+0.235/car_max(6,d))*(1.09+1.02*b.skill)*(1+car_max(0,1-known/2));
        wide*=1+3*bot_length(v[0],v[2]); if walk_fast(p) wide*=1.4; b.to_yaw=2*wide*bot_spread(b); b.to_pitch=1.3*wide*bot_spread(b)-0.12*wide; b.error_at=server_clock+14+cast(u32)(22*bot_roll(b));
    }
    b.err_yaw+=(b.to_yaw-b.err_yaw)*0.12; b.err_pitch+=(b.to_pitch-b.err_pitch)*0.12;
    yaw:=bot_toward(at[0]-eye[0],at[2]-eye[2])+b.err_yaw; pitch:=cast(float)atan2_fn(at[1]-eye[1],car_max(0.3,d))+b.err_pitch; bot_turn(b,yaw,pitch,0.10);
    held:=cell_active(f); if (f.holstered || held!=cell) && !f.switch_queue && !f.switch_ticks && !f.reload_ticks { if server_clock%6==0 a.slot=cell; }
    a.aim=d>9 && n!=GUN_SG;
    // The owner wants bots on their feet and strafing, one way for a second or two and then the other.
    if !b.strafe || server_clock>=b.strafe_until { b.strafe=ifx b.strafe then -b.strafe else ifx bot_roll(b)<0.5 then cast(float)1 else -1; b.strafe_until=server_clock+60+cast(u32)(60*bot_roll(b)); }
    for 1..2 { r:=walk_step(p.x,p.z,b.strafe*car_cos(b.yaw)*0.5,-b.strafe*car_sin(b.yaw)*0.5,p.ground,1.74,false,false); if r.ok && r.floor_y>p.ground-1 { m.side=b.strafe; break; } b.strafe= -b.strafe; } // the other way at a wall or an edge
    if (n==GUN_SG && d>8) || !fresh { m.forward=1; m.sprint=!fresh && server_clock-b.seen>60; }
    if f.holstered || f.reload_ticks || f.switch_ticks || held!=cell || !fresh || server_clock<b.fire_at || server_clock<b.next_shot || f.held || f.cooldown[n-1] return;
    if walk_abs(vehicle_wrap(yaw-b.yaw))>0.05+0.25/car_max(3,d) return;
    a.trigger=true; if !f.magazine[n-1] return;
    b.burst+=1; pause:=4+cast(u32)(9*bot_roll(b)); if d>60 pause+=8; if b.burst>=3+cast(u32)(4*(1-b.skill)) { b.burst=0; pause+=24+cast(u32)(40*bot_roll(b)); } b.next_shot=server_clock+spec.interval+pause;
}

// ---- Cover. The owner wants bots to break off behind something, above all to
// treat themselves, and to come out again. A place counts when a straight walk
// leads there and the enemy's eyes reach neither its chest nor its head.
BOT_COVER_LOOKS :: 2; // rings looked over in a tick, of all bots together. All four at once took longer than a tick may
bot_cover_looks:int; bot_covers,bot_cover_heals,bot_peeks,bot_peeks_met:int; // the last four for bot_test
bot_wounded :: (f:*Fighter)->bool { return (f.bleed && medicine_ready(f,1)) || (f.hp<70 && (medicine_ready(f,1) || medicine_ready(f,2)) && !f.effects[0] && !f.effects[4]); }
bot_treat :: (f:*Fighter,a:*Game_Actions) { kit:=medicine_ready(f,2) && (f.hp<50 || !medicine_ready(f,1)); if kit a.kit=true; else a.bandage=true; }
bot_cover_find :: (b:*Bot,p:*Walker)->bool {
    eye:V3=.[b.ex,b.ey+1.6,b.ez]; turn:=6.283*bot_roll(b);
    rings:=float.[2.5,5,8,12]; r:=rings[b.cover_ring]; b.cover_ring=(b.cover_ring+1)%rings.count;
    for i:0..7 {
        way:=turn+cast(float)i*0.7854; x:=p.x+r*car_sin(way); z:=p.z+r*car_cos(way); if bot_length(x-b.ex,z-b.ez)<6 || !bot_inside(x,z,1) continue;
        if strike_clear(eye,.[x,p.ground+1.05,z]) || strike_clear(eye,.[x,p.ground+1.6,z]) continue;
        got,y:=bot_line(p.x,p.ground,p.z,x,z,r); if got<r-0.05 || walk_abs(y-p.ground)>1.2 continue;
        if walk_abs(y-p.ground)>0.2 && (strike_clear(eye,.[x,y+1.05,z]) || strike_clear(eye,.[x,y+1.6,z])) continue; // higher or lower than it looked
        b.hide=.[x,y,z]; b.peek=.[p.x,p.ground,p.z]; return true;
    }
    return false;
}
// Runs to a place that is far, and steps to a close one with its face to the enemy.
bot_step_to :: (b:*Bot,p:*Walker,at:V3,m:*Motion_Input)->bool { // true when it is there
    dx:=at[0]-p.x; dz:=at[2]-p.z; d:=bot_length(dx,dz); if d<0.4 return true;
    if d>2.5 { way:=bot_toward(dx,dz); bot_turn(b,way,0,0.2); if walk_abs(vehicle_wrap(way-b.yaw))<0.7 { m.forward=1; m.sprint=true; } return false; }
    bot_turn(b,bot_toward(b.ex-p.x,b.ez-p.z),0,0.14); sn:=car_sin(b.yaw); cs:=car_cos(b.yaw); ahead:=(-dx*sn-dz*cs)/d; side:=(dx*cs-dz*sn)/d;
    if walk_abs(ahead)>0.38 m.forward=ifx ahead>0 then cast(float)1 else -1; if walk_abs(side)>0.38 m.side=ifx side>0 then cast(float)1 else -1; return false;
}
bot_expose :: (b:*Bot,least:u32) { b.cover=.NONE; b.cover_after=server_clock+least; b.cover_want=server_clock+least+120+cast(u32)(240*bot_roll(b)); }
bot_take_cover :: (k:int,m:*Motion_Input,a:*Game_Actions)->bool { // true while it does this instead of shooting
    b:=*bots[k]; p:=*server_peers[k].player; f:=*server_peers[k].fighter; seen:=server_clock-b.seen<15; hurt:=bot_wounded(f); near:=bot_length(b.ex-p.x,b.ez-p.z)<7;
    if near || !bot_armed(f) { if b.cover!=.NONE bot_expose(b,60); return false; }
    if b.cover=={
        case .NONE;
            if !b.cover_want b.cover_want=server_clock+90+cast(u32)(240*bot_roll(b)); // it shoots for a while first
            if server_clock<b.cover_after || p.y || !(hurt || f.reload_ticks || server_clock>=b.cover_want) || bot_cover_looks>=BOT_COVER_LOOKS || bot_hurried() return false;
            bot_cover_looks+=1; if !bot_cover_find(b,p) { if !b.cover_ring b.cover_after=server_clock+90; return false; } b.cover_ring=0;
            b.cover=.GO; b.cover_until=server_clock+60*4; bot_covers+=1; #through;
        case .GO;
            if bot_step_to(b,p,b.hide,m) { b.cover=.STAY; b.cover_until=server_clock+40+cast(u32)(80*bot_roll(b)); return true; }
            if server_clock>b.cover_until { bot_expose(b,120); return false; } return true;
        case .STAY;
            if seen { bot_expose(b,45); return false; } // found
            bot_turn(b,bot_toward(b.peek[0]-p.x,b.peek[2]-p.z),0,0.12); // toward where somebody would come around
            if f.heal_ticks || f.reload_ticks { if b.cover_until<server_clock+20 b.cover_until=server_clock+20; return true; }
            if hurt { if !walk_fast(p) && !p.y && (server_clock+cast(u32)k)%10==0 { bot_treat(f,a); bot_cover_heals+=1; } if b.cover_until<server_clock+20 b.cover_until=server_clock+20; return true; }
            c:=cell_active(f); if c && c<4 && !f.holstered { n:=gun_number(f.cells[c-1]); if n && n<=CALIBERS && f.magazine[n-1]*2<gun_specs[n-1].capacity && f.reserve[n-1] { a.reload=(server_clock+cast(u32)k)%10==0; return true; } }
            if server_clock>=b.cover_until { b.cover=.PEEK; b.cover_until=server_clock+60*3; bot_peeks+=1; } return true;
        case .PEEK;
            if seen { bot_peeks_met+=1; bot_expose(b,60); return false; }
            there:=bot_step_to(b,p,b.peek,m); if there bot_turn(b,bot_toward(b.ex-p.x,b.ez-p.z),0,0.14);
            if there && b.cover_until>server_clock+60 b.cover_until=server_clock+60; // looks for a second, then goes after them
            if server_clock>b.cover_until { bot_expose(b,120); return false; } return true;
    }
    return false;
}

// ---- Feet, wheels and canopy.
// Stuck, it looks for a fence or another thing that rounds break, first toward
// its goal and then the way it faces, and shoots until that is gone.
BOT_FENCE :: 3.0;
// Twenty seconds in one place on the way to something: it gives that up and
// goes where the way is clear for longest, out of a few directions.
bot_detours:int; // for bot_test
bot_detour :: (k:int) {
    b:=*bots[k]; p:=*server_peers[k].player; if b.goal==.LOOT || b.goal==.BAG bot_avoid(b,b.goal_id); if b.goal==.CAR bot_avoid(b,1000000+b.goal_id);
    best:float; way:float; walk_ghosts=true; for 1..10 { a:=6.283*bot_roll(b); got:=bot_line(p.x,p.ground,p.z,p.x+14*car_sin(a),p.z+14*car_cos(a),14); if got>best { best=got; way=a; } } walk_ghosts=false;
    bot_detours+=1; b.here_at=server_clock-60*12; b.fence_after=0; if best<2 { b.stuck=3; b.path_count=0; b.ask_after=server_clock+30; b.leap=true; b.free_until=server_clock+30; b.free_side=0; return; }
    x:=p.x+(best-0.7)*car_sin(way); z:=p.z+(best-0.7)*car_cos(way); bot_aim_for(b,.PLACE,0,x,p.ground,z,1.2,60*12); b.urgent=true;
}
bot_fences:int; // for bot_test
bot_fence_find :: (k:int) {
    b:=*bots[k]; p:=*server_peers[k].player; to:=bot_toward(b.x-p.x,b.z-p.z);
    for turn:float.[0,0.5,-0.5,1,-1] for high:float.[1,0.5] {
        way:=to+turn; q:Prop_Scan; q.origin=.[p.x,p.ground+high,p.z]; q.delta=.[-BOT_FENCE*car_sin(way),0,-BOT_FENCE*car_cos(way)]; prop_scan(*q);
        key:= -1; t:=q.limit; if q.owner { kind:=cover_table.kind[q.owner-1]; if kind>=3 && kind<=6 key=q.owner-1; }
        if key<0 for i:0..prop_count-1 { o:=prop_keys[i]; kind:=cover_table.kind[o]; if kind>=3 && kind<=6 && prop_nearest[o]<=t { t=prop_nearest[o]; key=o; } }
        prop_clear(); if key<0 continue;
        b.fence=key+1; b.fence_at=prop_add(q.origin,q.delta,t); b.fence_until=server_clock+60*8; return;
    }
}
bot_fence :: (k:int,a:*Game_Actions)->bool { // true while it is at it
    b:=*bots[k]; peer:=*server_peers[k]; p:=*peer.player; f:=*peer.fighter; cell:=bot_armed(f);
    if !b.fence { if !b.stuck || server_clock<b.fence_after || !cell || p.y return false; b.fence_after=server_clock+60*2; bot_fence_find(k); if !b.fence return false; }
    if net_breaks[b.fence-1] || !cell || server_clock>b.fence_until { if net_breaks[b.fence-1] { b.stuck=0; b.path_count=0; b.ask_after=0; bot_fences+=1; } else b.fence_after=server_clock+60*20; b.fence=0; return false; }
    eye:=bot_eye(p); d:=prop_sub(b.fence_at,eye); far:=bot_length(d[0],d[2]); yaw:=bot_toward(d[0],d[2]); bot_turn(b,yaw,cast(float)atan2_fn(d[1],car_max(0.2,far)),0.14); b.stuck_x=p.x; b.stuck_z=p.z; b.stuck_at=server_clock;
    n:=gun_number(f.cells[cell-1]); held:=cell_active(f); if (f.holstered || held!=cell) && !f.switch_queue && !f.switch_ticks && !f.reload_ticks { if server_clock%6==0 a.slot=cell; }
    if f.holstered || f.reload_ticks || f.switch_ticks || held!=cell || f.held || f.cooldown[n-1] || server_clock<b.next_shot || walk_abs(vehicle_wrap(yaw-b.yaw))>0.12 return true;
    a.trigger=true; b.next_shot=server_clock+gun_specs[n-1].interval+4; return true;
}
// Probe both shoulders and then the way back. Hold a reachable waypoint
// until clear of the trunk, so a direct approach cannot erase the sidestep.
bot_clear_obstacle :: (b:*Bot,p:*Walker,way:float)->bool {
    best:float; next:V3;
    for angle:float.[1.04,-1.04,1.57,-1.57,2.13,-2.13,2.65,-2.65,3.14159] {
        yaw:=way+angle; dx:= -car_sin(yaw); dz:= -car_cos(yaw);
        got,y:=bot_line(p.x,p.ground,p.z,p.x+dx*2.6,p.z+dz*2.6,2.6);
        if got<1 || walk_abs(y-p.ground)>1.1 continue;
        x:=p.x+dx*got; z:=p.z+dz*got;
        onward:=bot_line(x,y,z,b.x,b.z,3);
        score:=got+onward-0.25*walk_abs(angle);
        if score>best { best=score; next=.[x,y,z]; }
    }
    if !best return false;
    b.path[0]=next; b.path_at=0; b.path_count=1; b.hop[0]=false; b.leap=false;
    return true;
}
bot_walk :: (k:int,m:*Motion_Input,a:*Game_Actions) {
    b:=*bots[k]; p:=*server_peers[k].player; far:=bot_length(b.x-p.x,b.z-p.z); if server_clock<b.free_until { m.forward=ifx b.free_side then cast(float)0 else 1; m.side=b.free_side; m.jump=b.leap; b.leap=false; return; }
    if b.off { if b.path_at>=b.path_count && !b.waiting && server_clock>=b.ask_after bot_ask(k); }
    else if b.path_at>=b.path_count && !b.waiting && server_clock>=b.ask_after {
        // Straight on where that works, which is most of the way outside.
        walk_ghosts=true; most:float=9; got,y:=bot_line(p.x,p.ground,p.z,b.x,b.z,most); walk_ghosts=false; whole:=far<=most;
        if got>=car_min(far,most)-0.05-(ifx whole then b.near else 0) && (!whole || walk_abs(y-b.y)<1.3) { dx:=(b.x-p.x)/car_max(0.01,far); dz:=(b.z-p.z)/car_max(0.01,far); step:=ifx whole then got else got-1.5; b.path[0]=.[p.x+dx*step,y,p.z+dz*step]; b.hop[0]=false; b.path_count=1; b.path_at=0; }
        else if !bot_ask(k) b.ask_after=server_clock+4; // all searches are busy
    }
    if bot_fence(k,a) return;
    if b.path_at>=b.path_count { b.stuck_x=p.x; b.stuck_z=p.z; b.stuck_at=server_clock; return; }
    q:=b.path[b.path_at]; dx:=q[0]-p.x; dz:=q[2]-p.z; d:=bot_length(dx,dz); if d<0.32 && walk_abs(q[1]-p.ground)<1.4 { b.path_at+=1; return; } if b.hop[b.path_at] m.jump=p.y==0 && (server_clock+cast(u32)k)%12==0;
    way:=bot_toward(dx,dz); left:=d; for i:b.path_at+1..b.path_count-1 left+=bot_length(b.path[i][0]-b.path[i-1][0],b.path[i][2]-b.path[i-1][2]);
    bot_turn(b,way,-0.05,0.16); err:=walk_abs(vehicle_wrap(way-b.yaw));
    if err<0.5 || (d>1.5 && err<0.9) m.forward=1; m.sprint=m.forward>0 && !b.hop[b.path_at] && d>2.2 && (left>5 || far>12);
    if server_clock>=b.door_at && (server_clock+cast(u32)k)%5==0 {
        reach:float64=1.3; index:=walk_panel_hit(.[p.x,p.ground+1.2,p.z],.[-reach*car_sin(way),0,-reach*car_cos(way)],1);
        if index>=0 && solid_panels[index].kind==PANEL_DOOR { slot:=net_door_slot[index]; if !slot || !net_doors[slot-1].open { b.yaw=way; b.pitch= -0.1; a.interact=true; m.forward=0; b.door_at=server_clock+55; } }
    }
    if server_clock<b.door_at && b.door_at-server_clock>18 m.forward=0;
    if server_clock-b.stuck_at>=70 {
        if bot_length(p.x-b.stuck_x,p.z-b.stuck_z)<0.6 { b.stuck+=1; b.path_count=0; if !bot_clear_obstacle(b,p,way) { b.free_until=server_clock+18; b.free_side=ifx b.stuck%3==0 then cast(float)1 else ifx b.stuck%3==1 then cast(float)0 else -1; b.leap=true; } } else if b.stuck>0 && far<bot_length(b.x-b.stuck_x,b.z-b.stuck_z)-2 b.stuck-=1;
        b.stuck_x=p.x; b.stuck_z=p.z; b.stuck_at=server_clock;
    }
}
// Up there for twenty seconds, or stuck there, it takes the cheapest way down:
// stairs, a low side, or a jump that it survives.
bot_roof :: (k:int)->bool {
    b:=*bots[k]; p:=*server_peers[k].player; if p.y || (server_clock+cast(u32)k)%BOT_LEARN return b.off; // four times a second, because the height of the ground costs a lot
    if p.ground-cast(float)round_terrain(p.x,p.z)<2.6 || walk_abs(p.ground-b.high_y)>2 || !b.high_at { if b.off { b.off=false; bot_forget(b); } b.high_at=server_clock; b.high_y=p.ground; return false; }
    if b.off { if server_clock>b.off_until { b.off=false; bot_forget(b); b.high_at=server_clock; } return b.off; }
    if server_clock-b.high_at<60*20 && b.stuck<3 return false;
    bot_forget(b); b.off=true; b.off_y=p.ground; b.off_yaw=6.283*bot_roll(b); b.off_until=server_clock+60*40; b.ask_after=0; b.stuck_at=server_clock; return true;
}
bot_reach_goal :: (k:int,m:*Motion_Input,a:*Game_Actions,v:*Vehicle_Action,item:*Loot_Command) {
    b:=*bots[k]; p:=*server_peers[k].player; d:=bot_length(b.x-p.x,b.z-p.z); level:=walk_abs(b.y-p.ground);
    if b.stuck>6 { if b.goal==.LOOT || b.goal==.BAG bot_avoid(b,b.goal_id); if b.goal==.CAR bot_avoid(b,1000000+b.goal_id); bot_forget(b); b.rest_until=server_clock+30; return; }
    if b.goal=={
        case .LOOT; #through; case .BAG;
            if d<2.8 && level<2.2 && server_clock>=b.act_after && (server_clock+cast(u32)k)%6==0 {
                key:u32; if b.goal==.LOOT key=field_items[field_index[b.goal_id-200000]-1]; else for t:net_drops if t.id==b.goal_id key=net_drop_items[it_index];
                if !b.goal_entry && bot_tears(*server_peers[k].fighter,key) && loot_touch(p,b.x,b.y+loot_height(key)*0.55,b.z) {
                    m.forward=0; if walk_fast(p) return; // a sprint would end the work
                    item.*=.{take=b.goal_id,item=key,op=SHRED_OP}; b.act_after=server_clock+SHRED_TICKS+20; b.car_tries+=1; if b.car_tries>3 { bot_avoid(b,b.goal_id); bot_forget(b); } return;
                }
                if loot_touch(p,b.x,b.y+loot_height(key)*0.55,b.z) { f:=*server_peers[k].fighter; if b.goal_entry key=net_bags[b.goal_entry-1].item; item.*=.{take=b.goal_id,item=key,entry=b.goal_entry,drop=ifx grenade(key) then cast(u32)TO_PACK else bot_gun_cell(f,key)}; if b.goal==.LOOT item.entry=0; b.act_after=server_clock+24+cast(u32)(30*bot_roll(b)); m.forward=0; b.car_tries+=1; if b.car_tries>3 { bot_avoid(b,b.goal_id); bot_forget(b); } return; }
            }
            if d>1.8 b.close_at=server_clock; else if server_clock-b.close_at>150 { bot_avoid(b,b.goal_id); bot_forget(b); return; }
            if d<b.near+0.1 && level<1.3 { b.stuck+=1; if b.stuck>4 { bot_avoid(b,b.goal_id); bot_forget(b); return; } b.near=car_max(0.3,b.near-0.4); b.path_count=0; }
        case .CAR;
            c:=*net_vehicles[b.goal_id]; if d<1.1 {
                eye:=bot_eye(p); dx:=c.x-p.x; dz:=c.z-p.z; way:=bot_toward(dx,dz); bot_turn(b,way,cast(float)atan2_fn(c.y+0.75-eye[1],bot_length(dx,dz)),0.2);
                if server_clock>=b.act_after && walk_abs(vehicle_wrap(way-b.yaw))<0.1 { if (c.occupants[0] && !bot_same_team(k,cast(int)c.occupants[0]-1)) || b.car_tries>5 { bot_avoid(b,1000000+b.goal_id); bot_forget(b); return; } v.interact=true; b.car_tries+=1; b.act_after=server_clock+25; }
                return;
            }
        case .PLACE; if d<b.near && level<3 { bot_forget(b); b.rest_until=server_clock+40+cast(u32)(90*bot_roll(b)); return; }
    }
    bot_walk(k,m,a);
}
BOT_KEY :: 120; // ticks behind the wheel before it takes the key
bot_chose:int; // bots that came down for a car
bot_keys,bot_wheels:int; // keys taken, and cars reached by those who came down for one. For bot_test
BOT_CRASHES :: 8; // in one place, before it gets out and walks
bot_cars_left,bot_cars_stuck:int; // cars left on arrival or for damage, and given up. For bot_test
bot_drive :: (k:int,m:*Motion_Input,v:*Vehicle_Action,item:*Loot_Command) {
    b:=*bots[k]; id:=cast(u32)k+1; c,seat:=vehicle_ride(id); p:=*server_peers[k].player;
    if seat>1 && c.occupants[0] && bot_same_team(k,cast(int)c.occupants[0]-1) { b.yaw=vehicle_wrap(c.angle+cast(float)3.1415927); b.pitch= -0.05; b.goal=.NONE; b.act_after=server_clock+30; return; } // rides along until the driver gets out
    if b.goal!=.PLACE { // just got in
        zone:=round_public_zone(); x,z:float; good:=false;
        if zone.known && !bot_inside(p.x,p.z,0.85) { a:=6.283*bot_roll(b); r:=cast(float)zone.tr*0.6*bot_roll(b); x=cast(float)zone.tx+r*car_cos(a); z=cast(float)zone.tz+r*car_sin(a); good=true; }
        else { town:=ifx bot_roll(b)<BOT_TOWNS then bot_town(b,p.x,p.z,1200) else 0; if town && county_place(p.x,p.z)!=town { ok,a,c:=bot_town_loot(k,town); if ok { x=a; z=c; good=true; } } }
        if !good && !(zone.known && !bot_inside(p.x,p.z,0.85)) for 1..20 { a:=6.283*bot_roll(b); r:=220+500*bot_roll(b); n:=field_query(p.x+r*car_cos(a),p.z+r*car_sin(a),40,bot_near.data,16); if !n continue; q:=*field_drops[bot_near[bot_pick(b,n)]]; if !bot_inside(q.x,q.z,0.85) continue; x=q.x; z=q.z; good=true; break; }
        if !good { x=p.x+100; z=p.z; } bot_aim_for(b,.PLACE,0,x,cast(float)round_terrain(x,z),z,24,60*150); b.crashes=0; b.back_until=0; b.veer_until=0; b.stuck_x=c.x; b.stuck_z=c.z; b.stuck_at=server_clock+240;
    }
    if b.car_in!=cast(u32)c.id { b.car_in=cast(u32)c.id; b.car_in_at=server_clock; if b.wheels { bot_wheels+=1; b.wheels=false; } }
    // The key comes along, so that nobody else drives off with the car. Not in the gas or under fire.
    if seat==1 && server_clock-b.car_in_at<BOT_KEY+90 && bot_inside(p.x,p.z,1) && (!b.hurt_at || server_clock-b.hurt_at>90) && !inventory_count(*server_peers[k].fighter,49) {
        hold:=*fleet_cargo[c.id]; row:u32; for i:0..cast(int)hold.count-1 if hold.items[i].item==49 { row=hold.items[i].id; break; }
        if row {
            v.handbrake=true; b.stuck_x=c.x; b.stuck_z=c.z; b.stuck_at=server_clock;
            if server_clock-b.car_in_at>=BOT_KEY && (server_clock+cast(u32)k)%12==0 { item.*=.{op=4,item=49,entry=row,quantity=1}; bot_keys+=1; }
            return;
        }
    }
    head:=c.angle+cast(float)3.1415927; b.yaw=vehicle_wrap(head); b.pitch= -0.05; pace:=walk_abs(c.speed); far:=bot_length(b.x-c.x,b.z-c.z);
    out:=far<24 || seat!=1 || c.damage>75000 || c.tank<50 || b.crashes>BOT_CRASHES || server_clock>b.goal_until || vehicle_overturned(c);
    if out {
        if pace>2.5 { m.forward=ifx c.speed>0 then cast(float)-1 else 1; v.handbrake=true; return; }
        if server_clock>=b.act_after { if b.crashes>BOT_CRASHES bot_cars_stuck+=1; else bot_cars_left+=1; v.interact=true; b.act_after=server_clock+40; b.car_after=server_clock+60*(ifx b.crashes>BOT_CRASHES then cast(u32)60 else 25); bot_avoid(b,1000000+cast(u32)c.id); bot_forget(b); } return;
    }
    if pace<2 && bot_room(c) && bot_waits(k,0) { v.handbrake=true; b.stuck_x=c.x; b.stuck_z=c.z; b.stuck_at=server_clock; b.goal_until=server_clock+60*150; return; }
    if b.crashes && bot_length(c.x-b.crash_x,c.z-b.crash_z)>35 b.crashes=0; // past it
    if server_clock<b.back_until { // the nose swings to the side that it will try next
        m.forward= -1; m.side=b.veer; if pace<0.4 && b.back_until-server_clock<45 b.back_until=server_clock; b.stuck_x=c.x; b.stuck_z=c.z; b.stuck_at=server_clock; b.veer_until=server_clock+150; return;
    }
    if (server_clock+cast(u32)k)%5==0 && !bot_hurried() { // feel for the clearest way near the wanted one
        want:=vehicle_wrap(bot_toward(b.x-c.x,b.z-c.z)-head); best:float= -100; long:=car_min(12+pace*1.3,34); if long>far long=far;
        // The most promising way first. A way that could not win even if it were
        // clear is not looked at, because the rays are what driving costs.
        turns:=float.[0,0.3,-0.3,0.65,-0.65,1.1,-1.1]; hopes:[7]float; for turn:turns { hopes[it_index]=2.2-walk_abs(vehicle_wrap(want-turn))*0.7-walk_abs(turn)*0.15; if server_clock<b.veer_until && turn*b.veer<=0 hopes[it_index]-=1.2; }
        for 1..7 {
            top:=0; for hopes if it>hopes[top] top=it_index; if hopes[top]<=best break; turn:=turns[top]; hope:=hopes[top]; hopes[top]= -1000;
            way:=head+turn; sn:= -car_sin(way); cs:= -car_cos(way); x0:=c.x+sn*3; z0:=c.z+cs*3; x1:=c.x+sn*long; z1:=c.z+cs*long; y1:=cast(float)round_terrain(x1,z1);
            t:float=0.05; if walk_abs(x1-112)<8000 && walk_abs(z1+246)<8000 && y1-c.y<long*0.55 && c.y-y1<long*0.6 { t=frag_trace(.[x0,c.y+0.85,z0],.[x1-x0,y1+0.85-c.y-0.85,z1-z0],true); if blast_surface(.[x1,y1,z1])==3 t=car_min(t,0.3); }
            for side:float.[-1.1,1.1] if t>0.05 && hope-2.2*(1-t)>best { ox:=car_cos(way)*side; oz:= -car_sin(way)*side; s:=frag_trace(.[x0+ox,c.y+0.6,z0+oz],.[x1-x0,y1+0.6-c.y-0.6,z1-z0],true); t=car_min(t,s); } // the car is wide
            score:=hope-2.2*(1-t); if score>best { best=score; b.car_turn=turn; b.leap=t<0.6; b.room=3+t*(long-3); }
        }
    }
    m.side=car_range(-b.car_turn*2.2,-1,1); m.forward=1; top:float=ifx walk_abs(b.car_turn)>0.5 || b.leap then cast(float)8 else 17; if far<70 top=car_min(top,10); top=car_min(top,car_max(4,b.room*0.7)); if pace>top m.forward=ifx pace>top+3 then cast(float)-1 else 0;
    if server_clock>=b.stuck_at+90 {
        if bot_length(c.x-b.stuck_x,c.z-b.stuck_z)<2.5 && !c.hotwire { // back out, farther each time, and go around on one side, then on the other
            if !b.crashes { b.crash_x=c.x; b.crash_z=c.z; want:=vehicle_wrap(bot_toward(b.x-c.x,b.z-c.z)-head); b.veer=ifx (ifx b.car_turn then b.car_turn else want)<0 then cast(float)-1 else 1; } else if b.crashes%2==0 b.veer= -b.veer;
            b.crashes+=1; b.back_until=server_clock+75+20*cast(u32)(ifx b.crashes<5 then b.crashes else 5);
        }
        b.stuck_x=c.x; b.stuck_z=c.z; b.stuck_at=server_clock;
    }
}
// The named places with loot around them. Only what the gas leaves alone.
bot_town :: (b:*Bot,x:float,z:float,reach:float)->int { // one plus its number, 0 for none
    pick,seen:=0; for i:0..town_count-1 { t:=*towns[i]; if bot_length(t.x-x,t.z-z)<reach+t.r && bot_inside(t.x,t.z,0.8) { seen+=1; if bot_roll(b)*cast(float)seen<1 pick=i+1; } } return pick;
}
// Where to come down out of the loot around a point: by an AR if there is one
// that nobody else heads for, else by another gun, else by anything.
bot_land_pick :: (k:int,n:int)->*Frag_Drop,int { // and 3, 2 or 1
    best:*Frag_Drop; mark:=0;
    for j:0..n-1 {
        i:=cast(int)bot_near[j]; g:=gun_number(field_items[i]); m:=ifx g==1 then 3 else ifx g && g<=CALIBERS then 2 else 1; if m<=mark continue; d:=*field_drops[i];
        if m>1 { taken:=false; for o:bots if o.on && o.landing && it_index!=k && walk_abs(o.land_x-d.x)<6 && walk_abs(o.land_z-d.z)<6 { taken=true; break; } if taken m=1; if m<=mark continue; }
        best=d; mark=m; if m==3 break;
    }
    return best,mark;
}
// A gun inside one, else any loot there, else false. Not twice the same gun.
bot_town_loot :: (k:int,town:int)->bool,float,float {
    b:=*bots[k]; bx,bz:float; best:=0; q:=*towns[town-1]; x:=q.x; z:=q.z;
    for 1..24 { a:=6.283*bot_roll(b); r:=q.r*cast(float)sqrt_fn(bot_roll(b)); n:=field_query(x+r*car_cos(a),z+r*car_sin(a),25,bot_near.data,48); if n<4 continue; d,mark:=bot_land_pick(k,n); if mark>best && bot_inside(d.x,d.z,0.9) { best=mark; bx=d.x; bz=d.z; if best==3 break; } }
    return best>0,bx,bz;
}
BOT_WHEELS :: 0.5; // so many of those who choose where to land come down beside a car
bot_land_car :: (k:int)->bool {
    b:=*bots[k]; p:=*server_peers[k].player; best:=cast(float)420; found:=false;
    for i:0..fleet_count-1 {
        c:=*net_vehicles[fleet_ids[i]]; if c.damage>50000 || c.tank<1500 || c.air==2 continue;
        d:=bot_length(c.x-p.x,c.z-p.z); if d>=best || !bot_inside(c.x,c.z,0.85) || (b.town && county_place(c.x,c.z)!=b.town) continue;
        used:=false; for c.occupants if it used=true;
        for o:bots if o.on && o.wheels && it_index!=k && bot_length(o.land_x-c.x,o.land_z-c.z)<12 used=true; if used continue; // another one's
        best=d; b.land_x=c.x+6; b.land_z=c.z; found=true;
    }
    return found;
}
BOT_MATE :: 40; // metres from its leader that a teammate comes down at most
bot_glide :: (k:int,m:*Motion_Input) {
    b:=*bots[k]; p:=*server_peers[k].player;
    if !b.landing { // a place with loot not far from below. A team lands together
        b.landing=true; b.yaw=p.yaw; b.pitch=0; b.land_x=p.x; b.land_z=p.z; lead:=bot_leader(k); b.town=county_place(p.x,p.z); town,tx,tz:=false,0.0,0.0; if b.town && lead==k town,tx,tz=bot_town_loot(k,b.town);
        if lead!=k && bots[lead].landing { b.land_x=bots[lead].land_x+(bot_roll(b)-0.5)*30; b.land_z=bots[lead].land_z+(bot_roll(b)-0.5)*30; d,mark:=bot_land_pick(k,field_query(bots[lead].land_x,bots[lead].land_z,BOT_MATE,bot_near.data,64)); if mark>1 { b.land_x=d.x; b.land_z=d.z; } } // by a gun of its own
        else if bot_roll(b)<BOT_WHEELS && bot_land_car(k) { b.wheels=true; bot_chose+=1; }
        else if town { b.land_x=tx; b.land_z=tz; }
        else for 1..24 { a:=6.283*bot_roll(b); r:=330*bot_roll(b); n:=field_query(p.x+r*car_cos(a),p.z+r*car_sin(a),45,bot_near.data,64); if n<4*cast(int)net_round.size && it<17 continue; if n<4 continue; d,mark:=bot_land_pick(k,n); if mark==1 && it<12 continue; b.land_x=d.x; b.land_z=d.z; break; }
    }
    dx:=b.land_x-p.x; dz:=b.land_z-p.z; d:=bot_length(dx,dz); share:=d/car_max(20,p.y); pitch:float= -0.35; if share<0.35 pitch= -0.95; else if share<0.65 pitch= -0.6; if p.y<110 pitch=car_max(pitch,-0.4);
    if d>3 bot_turn(b,bot_toward(dx,dz),pitch,0.05); else b.pitch=pitch; m.forward=1;
}
bot_supplies :: (k:int,item:*Loot_Command) { // better armor out of the pack
    if free_on return;
    f:=*server_peers[k].fighter;
    for s:f.stash.spare if (s.item==15 && (f.vest<=0 || f.stash.vest_kind==1)) || (s.item==14 && f.vest<=0) || (helmet(s.item) && !f.helmet && server_clock-bots[k].bare_at>=BOT_BARE) { item.*=.{op=2,item=s.item,entry=cast(u32)it_index+1}; if helmet(s.item) bot_helmets+=1; return; }
    if f.work_left || f.heal_ticks || !bot_bare(f) || walk_fast(*server_peers[k].player) return;
    if bot_crafts(f) { item.*=.{item=BOT_VEST+1,entry=1,op=CRAFT_OP}; return; }
    // Only the scrap is missing, and there is a helmet to spare.
    if inventory_count(f,26) && inventory_count(f,28)>=4 && inventory_count(f,27)<2 for s:f.stash.spare if helmet(s.item) && f.helmet { item.*=.{item=s.item,entry=cast(u32)it_index+1,op=SHRED_OP}; return; }
}
bot_vests,bot_torn:int; // made, and things torn up for them, for the test
bot_helmets:int; // put on out of the pack, for the test
// Out of the way of a car, whatever else it is doing. A bot hears one that comes
// straight at it half a second to one and a half before, a good one sooner, and runs to the
// side it is already on, or to the other when that is closed. Up to a third do
// not notice, the worst shots most often, so that a car still catches some.
BOT_CAR :: 5.0; // metres a second. A slower car hurts little
bot_dodges:int; // for the test
bot_dodge :: (k:int,m:*Motion_Input,a:*Game_Actions) {
    b:=*bots[k]; if server_clock<b.deaf_until return; p:=*server_peers[k].player; notice:=1.6-1.1*car_max(0,b.skill); soonest:=notice;
    for i:0..fleet_count-1 {
        c:=*net_vehicles[fleet_ids[i]]; if c.speed<BOT_CAR && c.speed> -BOT_CAR continue;
        dx:=p.x-c.x; dz:=p.z-c.z; if dx*dx+dz*dz>60*60 || walk_abs(c.y-p.ground)>4 continue;
        ux:=car_sin(c.angle); uz:=car_cos(c.angle); speed:=c.speed; if speed<0 { speed= -speed; ux= -ux; uz= -uz; }
        kind:=*car_kinds[c.kind]; ahead:=dx*ux+dz*uz-cast(float)kind.length; off:=dx*uz-dz*ux;
        if ahead< -2*cast(float)kind.length || ahead>speed*soonest || walk_abs(off)>cast(float)kind.width+1.5 continue;
        soonest=car_max(0,ahead)/speed; new:=server_clock>=b.dodge_until; if new { if bot_roll(b)<0.33*b.skill { b.deaf_until=server_clock+150; return; } bot_dodges+=1; }
        side:=ifx off<0 then cast(float)-1 else 1; if !new && uz*car_sin(b.dodge_way)-ux*car_cos(b.dodge_way)<0 && walk_abs(off)<0.8 side= -1; else if !new && walk_abs(off)<0.8 side=1; // it does not turn around in front of the car
        for 1..2 { r:=walk_step(p.x,p.z,side*uz*0.6,-side*ux*0.6,p.ground,1.74,false,false); if r.ok && r.floor_y>p.ground-1.5 break; side= -side; }
        b.dodge_way=cast(float)atan2_fn(side*uz,-side*ux); b.dodge_until=server_clock+15;
    }
    if server_clock>=b.dodge_until return;
    // Shooting it keeps its face to the enemy. Otherwise it turns and sprints.
    if !a.trigger && !a.aim bot_turn(b,bot_toward(car_sin(b.dodge_way),car_cos(b.dodge_way)),0,0.3);
    x:=car_sin(b.dodge_way); z:=car_cos(b.dodge_way); ahead:= -x*car_sin(b.yaw)-z*car_cos(b.yaw); side:=x*car_cos(b.yaw)-z*car_sin(b.yaw);
    m.forward=ifx ahead>0.38 then cast(float)1 else ifx ahead< -0.38 then cast(float)-1 else 0; m.side=ifx side>0.38 then cast(float)1 else ifx side< -0.38 then cast(float)-1 else 0;
    m.sprint=ahead>0.7; m.ctrl=false; m.crouch=false; m.prone=false; a.kit=false; a.bandage=false;
}
bot_gun_ahead :: (b:*Bot)->bool { if b.goal!=.LOOT return false; i:=cast(int)field_index[b.goal_id-200000]-1; return i>=0 && gun_number(field_items[i])!=0; } // without a gun it goes for one, and boxes only who is in its way
bot_think :: (k:int) {
    b:=*bots[k]; peer:=*server_peers[k]; p:=*peer.player; f:=*peer.fighter; id:=cast(u32)k+1; m:Motion_Input; a:Game_Actions; v:Vehicle_Action; item:Loot_Command; c:=*net_round_players[k];
    m.first_person=true;
    if b.life!=f.life { b.life=f.life; b.landing=false; b.wheels=false; b.car_in=0; b.off=false; b.high_at=0; bot_forget(b); b.enemy=0; b.cover=.NONE; b.cover_want=0; b.cover_ring=0; b.yaw=p.yaw; b.pitch=0; b.hp=f.hp; b.hurt_at=0; b.shots_base=0; }
    if f.hp>0 && c.phase!=ROUND_DONE {
        if net_round.phase<ROUND_LIVE { // waiting in the Fort
            if server_clock>=b.rest_until { b.rest_until=server_clock+60+cast(u32)(400*bot_roll(b)); b.strafe=ifx bot_roll(b)<0.35 then cast(float)1 else 0; b.turn_yaw=p.yaw+(bot_roll(b)-0.5)*3; b.leap=bot_roll(b)<0.2; }
            bot_turn(b,b.turn_yaw,-0.05,0.06); if b.strafe && c.phase==ROUND_FORT { net_patch=server_patch(k); walk_visit(net_patch,p.x,p.z,p.ground+p.y); walk_body_count=0; r:=walk_step(p.x,p.z,-car_sin(b.yaw)*0.6,-car_cos(b.yaw)*0.6,p.ground,1.74,false,false); if r.ok && walk_abs(cast(float)r.floor_y-p.ground)<0.3 m.forward=1; else b.strafe=0; } m.jump=b.leap; b.leap=false;
        } else if round_flying(id) bot_glide(k,*m);
        else {
            net_patch=server_patch(k); vehicle_select(id); walk_visit(net_patch,p.x,p.z,p.ground+p.y); walk_body_count=0; riding:=vehicle_seated(id); turn:=(server_clock+cast(u32)k*7)%BOT_LEARN;
            if f.hp<b.hp-3 { b.hurt_at=server_clock; if f.hurt[0].left { b.turn_yaw=f.hurt[0].yaw; b.turn_until=server_clock+50; } } b.hp=f.hp;
            if turn==0 && !riding && b.manner!=.HARMLESS && !bot_hurried() bot_look(k); fighting:=b.enemy && (server_clock-b.seen<240 || (b.cover!=.NONE && server_clock-b.seen<60*15)); if fighting { q:=*server_peers[b.enemy-1]; if !q.session || q.fighter.hp<=0 { b.enemy=0; fighting=false; } }
            if fighting && !bot_armed(f) && bot_length(b.ex-p.x,b.ez-p.z)>(ifx bot_gun_ahead(b) then cast(float)2.5 else 7) fighting=false; // unarmed, so look for a gun instead
            if turn==5 && !b.off && !fighting bot_decide(k);
            if riding || fighting || b.goal==.NONE || f.heal_ticks || bot_length(p.x-b.here_x,p.z-b.here_z)>4 { b.here_x=p.x; b.here_z=p.z; b.here_at=server_clock; } else if server_clock-b.here_at>60*20 && !b.off bot_detour(k);
            if riding || !fighting { b.cover=.NONE; b.cover_want=0; }
            if !riding b.car_in=0;
            if riding bot_drive(k,*m,*v,*item);
            else if fighting { b.path_count=0; if b.manner==.STAY || !bot_take_cover(k,*m,*a) bot_fight(k,*m,*a); }
            else {
                calm:=server_clock-b.hurt_at>90 || !b.hurt_at; hurt:=(f.bleed && f.bandages) || (f.hp<70 && (f.bandages || f.kits) && !f.effects[0] && !f.effects[4]);
                if f.heal_ticks { if walk_abs(p.side)+walk_abs(p.forward)<0.1 m.ctrl=false; }
                else if hurt && calm && p.y==0 { if !walk_fast(p) && (server_clock+cast(u32)k)%10==0 { if f.kits && f.hp<50 a.kit=true; else if f.bandages a.bandage=true; else a.kit=true; } }
                else if f.work_left && f.work_from {} // stands where it tears something up
                else if server_clock<b.turn_until bot_turn(b,b.turn_yaw,0,0.1);
                else {
                    if bot_roof(k) bot_walk(k,*m,*a);
                    else if b.goal!=.NONE bot_reach_goal(k,*m,*a,*v,*item); else if (server_clock+cast(u32)k)%90==0 { b.turn_yaw=b.yaw+(bot_roll(b)-0.5)*2; b.turn_until=server_clock+30; }
                    if f.work_left || (bot_crafts(f) && !b.urgent) m.sprint=false;
                    if turn==9 && !item.take { bot_supplies(k,*item); cell:=cell_active(f); if cell && cell<4 && !f.holstered && !f.reload_ticks { n:=gun_number(f.cells[cell-1]); if n && n<=CALIBERS && f.magazine[n-1]*2<gun_specs[n-1].capacity && f.reserve[n-1] a.reload=true; } }
                }
            }
            if !riding && b.manner!=.STAY bot_dodge(k,*m,*a);
            if b.manner==.STAY { m.side=0; m.forward=0; m.sprint=false; }
        }
    }
    if f.work_left==1 { if f.work_recipe==BOT_VEST+1 bot_vests+=1; else if f.work_item bot_torn+=1; }
    // A lost helmet is replaced after two seconds, in a fight and in a car too.
    if f.helmet || f.hp<=0 || net_round.phase!=ROUND_LIVE b.bare_at=server_clock;
    else if server_clock-b.bare_at>=BOT_BARE && (server_clock+cast(u32)k)%15==0 && !item.take && !item.op bot_supplies(k,*item);
    m.yaw=b.yaw; if !vehicle_seated(id) m.yaw-=f.drift; m.pitch=car_range(b.pitch,-1.3,1.35); m.aim=a.aim;
    next:=peer.ack+1; i:=next%NET_WINDOW; peer.inputs[i]=m; peer.items[i]=item; peer.actions[i]=net_pack(a,v)|((f.life&255)<<23); peer.newest=next;
}
bots_think :: () {
    if !bots_most return;
    began:=stopwatch();
    for *p:server_peers if p.session { at:V3=.[p.player.x,p.player.ground+p.player.y,p.player.z]; w:=*bot_was[it_index]; s:=*bot_speed[it_index]; for i:0..2 { d:=at[i]-w.*[i]; if d>1 || d< -1 d=0; s.*[i]+=(d-s.*[i])*0.2; } w.*=at;
        s2:=*bot_noise[it_index]; if p.fighter.shots!=s2.shots { if p.fighter.shots>s2.shots s2.*=.{p.fighter.shots,server_clock,p.player.x,p.player.z}; else s2.shots=p.fighter.shots; } }
    bots_until=began+BOT_TIME/1000000.0; bot_searching(); bot_cover_looks=0;
    for i:0..NET_SLOTS-1 { // another one first each tick
        k:=(cast(int)server_clock*37+i)%NET_SLOTS; p:=*server_peers[k]; if !p.session || !bots[k].on continue;
        if net_round.phase>=ROUND_LIVE && p.fighter.dead_ticks>BOT_BODY bot_drop(k,true); else bot_think(k);
    }
}
