// The authority owns who is in a match, the countdown, the drop, gas, places and the next one. On the airfield
// everybody waits until the countdown has run out.
round_fort_ticks:u32=1920; round_minimum:u32=1; round_admit_ticks:u32=12;
round_few:u32=NET_SLOTS;
// With at most round_few players at the drop the first zone is closed from the start and everybody lands inside
// it. In every match, a full one too.
round_is_few :: (n:int)->bool { return n<=cast(int)round_few; }
round_deadline,round_since:u32;
round_admit:[NET_SLOTS]u32;
round_last:[NET_SLOTS]Motion_Input;
// The flight before its first bridged tick, and how many ticks were bridged.
Round_Bridge :: struct { player:Walker; glide:Round_Player; ticks:u32; }
round_bridge:[NET_SLOTS]Round_Bridge;
COAST_TICKS :: 3;
round_planned,round_warm:int; // round_planned: who the plan is for, 0 for none
round_places:[NET_SLOTS]Round_Spot; // by ordinal, with the landing point under it
round_floor:[NET_SLOTS]float64;
round_serial:u32;
// Gun number to index into br.causes.
round_weapon_cause:=u32.[1,2,3,4,5,10,11,12,13,14,15,16,17];
// What kind of match it is: alone, in twos or in threes, or Training, which never ends, or FREEPLAY, which is Training
// with nobody else in it. The next one begins at once.
round_size:u32=1;
round_open :: (size:u32,training:bool,freeplay:bool) {
    round_size=ifx training then 1 else size; training_on=training; free_on=freeplay;
    bots_most=ifx freeplay then cast(u32)FREE_BOTS else panel_bots;
    if training training_open();
    net_patch=*server_coast_patches[0]; yard_open();
    round_reset();
}
round_clear :: () {
    panel_go=false; if !training_on bots_most=panel_bots;
    net_round=.{}; net_round.active=1; net_round.size=round_size; net_round.phase=ROUND_QUEUE;
    net_match=.{}; net_match.elimination=true; net_match.scavenge=true;
    round_serial+=1;
    net_round.seed=cast(u32)random_int(1,60000);
    net_round.loot=chance()|1;
    field_shuffle(net_round.loot);
    for *c:net_round_players c.*=.{};
    for *n:round_harm_life n.*=.{};
    round_planned=0; round_warm=0;
    // Always live, a moment after the drop and long before any gas.
    if training_on { net_round.training=ifx free_on then cast(type_of(net_round.training))2 else 1; net_round.phase=ROUND_LIVE; net_round.seconds=2; net_match.started=true; }
}
// Everything whole, shut and in its place again
round_mend :: () {
    net_break_reset(); door_reset();
    for *d:prop_damage d.*=0;
    field_restore();
}
round_reset :: () {
    round_clear();
    round_mend();
    for *d:net_drops d.*=.{};
    for *b:net_bags b.*=.{};
    supply_reset();
    flying_count=0; net_frag_count=0;
    fleet_open();
    puts("Round reset");
}
round_alive :: ()->int {
    n:=0; for peer:server_peers if peer.session && peer.fighter.hp>0 n+=1;
    return n;
}
round_team_count :: ()->int {
    n:=0;
    for i:0..NET_SLOTS-1 {
        t:=net_round_players[i].team; if !t || !server_peers[i].session continue;
        fresh:=true;
        for k:0..i-1 if server_peers[k].session && net_round_players[k].team==t { fresh=false; break; }
        if fresh n+=1;
    }
    return n;
}
// The first color nobody else on the team has. It stays for the whole match.
round_choose_color :: (team:u32,id:u32)->u32 {
    used:u32; for c:net_round_players if server_peers[it_index].session && c.team==team && cast(u32)it_index+1!=id used|=cast(u32)1<<c.color;
    for k:1..TEAM_COLORS.count-1 if !((used>>cast(u32)k)&1) return cast(u32)k;
    return 1;
}
// Whoever queues alone plays alone. Teammates come from a party, and strangers
// only through Find a Group in the menu.
round_free_team :: ()->u32 {
    used:[NET_SLOTS+1]bool; for c:net_round_players if server_peers[it_index].session used[c.team]=true;
    for t:1..NET_SLOTS if !used[t] return cast(u32)t;
    return 1;
}
round_join :: (peer:*Net_Peer,id:u32,team:u32=0) {
    if !net_round.active return;
    c:=*net_round_players[id-1]; c.*=.{}; c.phase=ROUND_QUEUE; net_tiers[id-1]=0;
    if training_on { training_deploy(peer,id); return; }
    if net_round.size>1 { c.team=ifx team then team else round_free_team(); c.color=round_choose_color(c.team,id); }
    round_admit[id-1]=server_clock+round_admit_ticks;
    p:=*peer.player; p.*=.{}; p.pitch= -0.07; round_fort_place(id,p);
    round_planned=0;
}
// Everybody gathers on the airfield at Kite Flats, south of its hangars. The yard is every metre around this point that
// one can walk to without leaving the rectangle.
FORT_X :: -540.0; FORT_Z :: 2430.0;
YARD_X :: -572; YARD_Z :: 2388; YARD_W :: 64; YARD_D :: 84;
yard:[YARD_W][YARD_D]bool; yard_floor:[YARD_W][YARD_D]float; yard_spots:[YARD_W*YARD_D]s32; yard_count:int;
yard_open :: () {
    if yard_count return; walk_body_count=0; level:=cast(float)round_terrain(FORT_X,FORT_Z);
    a:=cast(int)FORT_X-YARD_X; b:=cast(int)FORT_Z-YARD_Z; yard[a][b]=true; yard_floor[a][b]=level; yard_spots[0]=cast(s32)(a*YARD_D+b); yard_count=1; at:=0;
    while at<yard_count {
        a=yard_spots[at]/YARD_D; b=yard_spots[at]%YARD_D; at+=1; y:=yard_floor[a][b]; walk_visit(net_patch,cast(float)(YARD_X+a),cast(float)(YARD_Z+b),y);
        for way:0..3 {
            u:=int.[1,-1,0,0][way]; v:=int.[0,0,1,-1][way]; c:=a+u; d:=b+v; if c<0 || c>=YARD_W || d<0 || d>=YARD_D || yard[c][d] continue;
            x:=cast(float64)(YARD_X+a); z:=cast(float64)(YARD_Z+b); feet:=cast(float64)y; ok:=true;
            for 1..5 { r:=walk_step(x,z,u*0.2,v*0.2,feet,1.74,false,false); if !r.ok || r.floor_y>feet+0.6 || r.floor_y<feet-0.6 { ok=false; break; } x+=u*0.2; z+=v*0.2; feet=r.floor_y; }
            if !ok continue;
            yard[c][d]=true; yard_floor[c][d]=cast(float)feet; yard_spots[yard_count]=cast(s32)(c*YARD_D+d); yard_count+=1;
        }
    }
}
yard_holds :: (x:float64,z:float64)->bool { a:=cast(int)(x-YARD_X+0.5); b:=cast(int)(z-YARD_Z+0.5); return x>=YARD_X && z>=YARD_Z && a<YARD_W && b<YARD_D && yard[a][b]; }
// Somewhere in the yard, a few steps from everybody else but beside a teammate
// who is already there. Everybody looks toward the middle.
round_fort_place :: (id:u32,p:*Walker) {
    seed:=(cast(int)id*7919+cast(int)server_clock)%2147483646+1; for 1..3 round_roll(*seed);
    friend:*Walker; team:=net_round_players[id-1].team;
    if net_round.size>1 for *other:server_peers if other.session && cast(u32)it_index+1!=id && net_round_players[it_index].team==team { friend=*other.player; break; }
    for i:0..23 {
        spot:=yard_spots[cast(int)(round_roll(*seed)*cast(float64)yard_count)%yard_count]; x:=cast(float64)(YARD_X+spot/YARD_D); z:=cast(float64)(YARD_Z+spot%YARD_D);
        if friend && i<12 { a:=round_roll(*seed)*ROUND_TAU; x=friend.x+2*cos_fn(a); z=friend.z+2*sin_fn(a); if !yard_holds(cast(float)x,cast(float)z) continue; }
        apart:float64=ifx i<12 && !friend then 6.0 else 1.2; near:=false;
        for *other:server_peers if other.session && cast(u32)it_index+1!=id { dx:=other.player.x-x; dz:=other.player.z-z; if dx*dx+dz*dz<apart*apart { near=true; break; } }
        if near && i<23 continue;
        level:=round_terrain(x,z); p.x=cast(float)x; p.z=cast(float)z; p.ground=cast(float)level; round_bodies(id,p); round_visit(x,z,level+7);
        h:=round_landing(x,z,level+22,false); if h==WALK_NONE || h>level+0.4 || h<level-0.6 continue;
        p.ground=cast(float)h; p.yaw=cast(float)atan2_fn(x-FORT_X,z-FORT_Z); return;
    }
    // In rows, when nothing else is left.
    p.x=FORT_X+cast(float)((id-1)%12)*1.1; p.z=FORT_Z-cast(float)((id-1)/12)*1.1; p.ground=cast(float)round_terrain(p.x,p.z); p.yaw=cast(float)3.1415927;
}
round_leave :: (id:u32) {
    if !net_round.active return;
    if net_round.phase<ROUND_LIVE || training_on net_round_players[id-1]=.{};
    round_planned=0;
}
round_bodies :: (id:u32,p:*Walker) {
    walk_body_count=0;
    for *other:server_peers if other.session && it_index+1!=id && other.fighter.hp>0 walk_body_near(p,*other.player,16);
}
round_soft_landing :: (id:u32)->bool {
    return net_round.active && (net_round.phase!=ROUND_LIVE || net_round_players[id-1].grace);
}
round_blame :: (victim:u32,killer:u32,cause:u32) {
    if !net_round.active return;
    net_round_players[victim-1].killer=killer; net_round_players[victim-1].reason=cause;
    round_head[victim-1]=false;
}
round_head:[NET_SLOTS]bool; // the last blow was a headshot
// Health each player took from each other one in the victim's present life. A
// bullet, arrow, blade or fist within 30 seconds earns the assist, as in
// arena_fell. Blasts, fire, fumes, cars and bleeding only add to the damage.
Round_Harm :: struct { session:u64; amount:float; tick:u32; }
round_harms:[NET_SLOTS][NET_SLOTS]Round_Harm; // by victim, then by who did it
Round_Life :: struct { session:u64; life:u32; }
round_harm_life:[NET_SLOTS]Round_Life;
round_harm :: (victim:u32,owner:u32,amount:float,hit:bool=false) {
    if !net_round.active || net_round.phase!=ROUND_LIVE || !owner || owner==victim || amount<=0 || !server_peers[owner-1].session return;
    if net_round.size>1 && net_round_players[owner-1].team==net_round_players[victim-1].team return;
    peer:=*server_peers[victim-1]; now_:=*round_harm_life[victim-1];
    if now_.session!=peer.session || now_.life!=peer.fighter.life { for *h:round_harms[victim-1] h.*=.{}; now_.session=peer.session; now_.life=peer.fighter.life; }
    h:=*round_harms[victim-1][owner-1];
    if h.session!=server_peers[owner-1].session { h.*=.{}; h.session=server_peers[owner-1].session; }
    h.amount+=amount; if hit h.tick=server_clock;
}
// The finish on the weapon that killed. One that is gone by now, after a slow
// death, shows the killer's own.
round_look :: (tell:*Round_Feed) {
    if !tell.killer return; item:u32; f:=*server_peers[tell.killer-1].fighter;
    if tell.cause>=1 && tell.cause<=5 item=cast(u32)gun_items[tell.cause-1]; else if tell.cause>=10 && tell.cause<=17 item=cast(u32)gun_items[tell.cause-5]; else return;
    c:=cell_find(f,item,true); held:u32; if c held=f.cell_look[c-1];
    tell.look=inventory_finish(f,item,held)/1000;
}
round_assist :: (tell:*Round_Feed) {
    round_look(tell);
    if !tell.killer || tell.killer==tell.victim return;
    peer:=*server_peers[tell.victim-1]; life:=round_harm_life[tell.victim-1];
    if life.session!=peer.session || life.life!=peer.fighter.life return;
    if net_round.size>1 && net_round_players[tell.killer-1].team==net_round_players[tell.victim-1].team return;
    total,most:float; who:u32;
    for h,i:round_harms[tell.victim-1] {
        total+=h.amount;
        if !h.tick || cast(u32)i+1==tell.killer || server_clock-h.tick>30*60 || h.session!=server_peers[i].session continue;
        if h.amount>most { most=h.amount; who=cast(u32)i+1; }
    }
    if !who return;
    tell.assist=who; tell.share=cast(u32)(10000*most/total+0.5); if !tell.share tell.share=1;
}
// Somebody lost their life to what owner threw, lit or drove.
round_credit :: (victim:u32,owner:u32,cause:u32) {
    if !owner || owner==victim || !server_peers[owner-1].session { round_blame(victim,0,cause); return; }
    round_blame(victim,owner,cause); server_peers[owner-1].fighter.kills+=1;
}
round_coast :: (peer:*Net_Peer,id:u32) {
    // Canopy input is continuous. Bridge a short gap with the last command.
    b:=*round_bridge[id-1]; if !b.ticks { b.player=peer.player; b.glide=net_round_players[id-1]; } b.ticks+=1;
    m:=round_last[id-1]; m.yaw=peer.player.yaw; m.pitch=peer.player.pitch; m.first_person=peer.player.first_person;
    net_patch=server_patch(id-1); round_bodies(id,*peer.player);
    a:Game_Actions; v:Vehicle_Action;
    round_command(id,*peer.player,*peer.fighter,*m,*a,*v);
}
// The late commands are here. Fly the bridged ticks again with them, as the
// player's own screen did. Without this the server was a tick of falling ahead
// for every late command, and the player's view jumped down by 16 cm each time.
round_late :: (peer:*Net_Peer,id:u32)->int {
    b:=*round_bridge[id-1]; n:=b.ticks; b.ticks=0;
    if !n || n>COAST_TICKS || !round_flying(id) return 1; // landed meanwhile, or gone too long
    b.ticks=n; round_owner(id,*peer.player,*net_round_players[id-1]); b.ticks=0;
    return cast(int)n+1;
}
// What the player is sent names the last command, so it leaves out the ticks
// that were bridged since. Everyone else sees them.
round_owner :: (id:u32,p:*Walker,c:*Round_Player) {
    b:=*round_bridge[id-1]; if !b.ticks || b.ticks>COAST_TICKS || !round_flying(id) return;
    p.*=b.player; g:=*b.glide;
    c.chute=g.chute; c.glide_x=g.glide_x; c.glide_z=g.glide_z; c.heading=g.heading; c.nose=g.nose; c.turn=g.turn; c.lift=g.lift;
}
// Spiral out to a clear standing place, searching from above the roofs.
round_place :: (x:float64,z:float64)->bool,float64,float64,float64 {
    for i:0..48 {
        a:=x+cast(float64)i*0.55*cos_fn(2.4*cast(float64)i); b:=z+cast(float64)i*0.55*sin_fn(2.4*cast(float64)i);
        ground_y:=round_terrain(a,b);
        round_visit(a,b,ground_y+30);
        y:=round_landing(a,b,ground_y+45,false);
        if y!=WALK_NONE return true,a,y,b;
    }
    return false,x,0,z;
}
// The owner wants real players to come down over towns and farms and not over
// fields. The places of a round stay as they are planned. A real player or team
// mostly swaps its own for one with buildings, where a bot would have been.
ROUND_TOWN :: 25;      // pieces of loot within about 100 m make a place worth it
ROUND_TOWN_SHARE :: 0.85;
round_loot:[256][256]u16; // pieces in every 64 m
round_worth :: (s:Round_Spot)->int {
    n:=0; for j:grid(cast(float)s.z,64)-1..grid(cast(float)s.z,64)+1 for k:grid(cast(float)s.x,64)-1..grid(cast(float)s.x,64)+1 if j>= -128 && j<128 && k>= -128 && k<128 n+=round_loot[j+128][k+128];
    return n;
}
round_to_towns :: (real:[]bool) {
    for *row:round_loot for *n:row.* n.*=0;
    for i:field_from..field_count-1 { d:=*field_drops[i]; j:=grid(d.z,64); k:=grid(d.x,64); if j>= -128 && j<128 && k>= -128 && k<128 round_loot[j+128][k+128]+=1; }
    seed:=cast(int)net_round.seed*7+1; seed%=2147483647; if seed<1 seed=1; round_roll(*seed); round_roll(*seed);
    for r,i:real if r {
        if round_roll(*seed)>ROUND_TOWN_SHARE || round_worth(round_spots[i])>=ROUND_TOWN continue;
        pick:= -1; seen:=0; for taken,k:real if !taken && round_worth(round_spots[k])>=ROUND_TOWN { seen+=1; if round_roll(*seed)*cast(float64)seen<1 pick=k; }
        if pick>=0 { s:=round_spots[i]; round_spots[i]=round_spots[pick]; round_spots[pick]=s; }
    }
}
// The owner wants more bots at the named places. So many of the bots, or of
// their teams, come down over one that the first zone leaves alone: one bot for
// every 20 pieces of loot there, up to a most. The others keep the places of the plan.
BOT_TOWNS :: 0.6; BOT_TOWN_MOST :: 45; BOT_TOWN_LOOT :: 20;
round_bots_to_towns :: (real:[]bool,zone:*Round_Zone) {
    came:[TOWNS]int; seed:=cast(int)net_round.seed*13+5; seed%=2147483647; if seed<1 seed=1; round_roll(*seed); round_roll(*seed);
    room:[TOWNS]int; for i:field_from..field_count-1 { at:=county_place(field_drops[i].x,field_drops[i].z); if at room[at-1]+=1; }
    for *n:room { n.*/=BOT_TOWN_LOOT; if n.*>BOT_TOWN_MOST n.*=BOT_TOWN_MOST; }
    for r,k:real if !r && round_roll(*seed)<BOT_TOWNS {
        pick:= -1; seen:=0; for i:0..town_count-1 { t:=*towns[i]; if (came[i]+1)*cast(int)net_round.size>room[i] continue; dx:=t.x-zone.x; dz:=t.z-zone.z; d:=zone.r-160-t.r*0.5; if d>0 && dx*dx+dz*dz<d*d { seen+=1; if round_roll(*seed)*cast(float64)seen<1 pick=i; } }
        if pick<0 return; q:=*towns[pick]; u:=q.x; v:=q.z;
        for 1..24 {
            a:=round_roll(*seed)*ROUND_TAU; d:=q.r*sqrt_fn(round_roll(*seed)); x:=u+d*cos_fn(a); z:=v+d*sin_fn(a); dx:=x-zone.x; dz:=z-zone.z; if dx*dx+dz*dz>(zone.r-160)*(zone.r-160) continue;
            clear:=true; for o:0..real.count-1 if o!=k { ox:=round_spots[o].x-x; oz:=round_spots[o].z-z; apart:=ifx real[o] then 100.0 else 25.0; if ox*ox+oz*oz<apart*apart { clear=false; break; } } if !clear continue;
            round_spots[k].x=x; round_spots[k].z=z; came[pick]+=1; break;
        }
    }
}
round_layout :: (n:int) {
    // Somebody real in the seat of a bot changes who drops where, but not how many.
    key:=n; for *p:server_peers if p.session && !bots[it_index].on key=key*131+it_index+1; if !key key=1;
    if round_planned==key return;
    round_planned=key; round_warm=0; inside:*Round_Zone; closed:=round_zone(0,net_round.seed,true); if round_is_few(n) inside=*closed;
    if net_round.size==1 {
        round_plan(n,net_round.seed,inside);
        real:[NET_SLOTS]bool; k:=0; for *p:server_peers if p.session { real[k]=!bots[it_index].on; k+=1; }
        some:[]bool; some.data=real.data; some.count=n; round_to_towns(some); round_bots_to_towns(some,*closed);
        for i:0..n-1 round_places[i]=round_spots[i];
    } else {
        ids:[NET_SLOTS]u32; count:=0;
        for t:1..NET_SLOTS for c:net_round_players
            if server_peers[it_index].session && c.team==cast(u32)t { ids[count]=cast(u32)t; count+=1; break; }
        round_plan(count,net_round.seed,inside);
        real:[NET_SLOTS]bool; for i:0..count-1 for *p:server_peers if p.session && !bots[it_index].on && net_round_players[it_index].team==ids[i] real[i]=true;
        some:[]bool; some.data=real.data; some.count=count; round_to_towns(some); round_bots_to_towns(some,*closed);
        ordinal:=0;
        for c:net_round_players if server_peers[it_index].session {
            anchor,member,members:int;
            for i:0..count-1 if ids[i]==c.team anchor=i;
            for k:0..NET_SLOTS-1 if server_peers[k].session && net_round_players[k].team==c.team {
                if k<it_index member+=1;
                members+=1;
            }
            a:=cast(float64)member*ROUND_TAU/cast(float64)members+cast(float64)net_round.seed;
            r:float64=14; if members==1 r=0;
            s:=round_spots[anchor]; s.x+=r*cos_fn(a); s.z+=r*sin_fn(a);
            round_places[ordinal]=s; ordinal+=1;
        }
    }
}
round_warm_next :: () {
    i:=round_warm; round_warm+=1;
    s:=*round_places[i];
    net_patch=server_patch(i); walk_body_count=0;
    ok,x,y,z:=round_place(s.x,s.z);
    if !ok for k:1..16 {
        d:=35+5*cast(float64)k;
        ok,x,y,z=round_place(s.x+d*cos_fn(cast(float64)k*2.4),s.z+d*sin_fn(cast(float64)k*2.4));
        if ok break;
    }
    // A canopy may still open over a steep surface. Touchdown is checked later.
    if !ok { x=s.x; z=s.z; y=round_terrain(x,z); }
    s.x=x; s.z=z; round_floor[i]=y;
}
round_phase :: (phase:u32,ticks:u32) {
    net_round.phase=phase; round_since=server_clock; round_deadline=server_clock+ticks;
    names:=string.["","Round queue","Round waiting on the airfield","Round deployed","Round finished"];
    puts(names[phase]);
}
round_deploy :: () {
    n:=round_alive();
    round_layout(n);
    while round_warm<n round_warm_next();
    fort_cars_close(); round_mend(); // the airfield is a part of the county
    for *d:net_drops d.*=.{};
    for *b:net_bags b.*=.{};
    supply_reset();
    net_round.filled=ifx round_is_few(n) then cast(u32)1 else 0;
    net_round.initial=cast(u32)n; net_match.started=true;
    round_phase(ROUND_LIVE,0);
    seed:=cast(int)net_round.seed*48271%2147483647+cast(int)server_clock;
    ordinal:=0;
    for *peer:server_peers if peer.session {
        f:=*peer.fighter; c:=*net_round_players[it_index]; s:=round_places[ordinal];
        stash:=f.stash; bandages:=f.bandages; kits:=f.kits; life:=f.life+1;
        inventory_spawn(f); f.stash=stash; f.bandages=bandages; f.kits=kits; f.life=life;
        seed=seed*16807%2147483647; f.seed=cast(u32)seed+1;
        team:=c.team; color:=c.color; c.*=.{}; c.team=team; c.color=color; c.phase=ROUND_LIVE; c.chute=1;
        height:=car_max(ROUND_CLEARANCE,ROUND_RELEASE-cast(float)round_floor[ordinal]);
        fx:float64=ROUND_X; fz:float64=ROUND_Z; if n>1 { fx=s.focus_x; fz=s.focus_z; }
        round_release(peer,c,s,round_floor[ordinal],height,fx,fz);
        ordinal+=1;
    }
}
round_release :: (peer:*Net_Peer,c:*Round_Player,s:Round_Spot,floor_y:float64,height:float,fx:float64,fz:float64) {
    p:=*peer.player; first:=p.first_person; p.*=.{}; p.first_person=first;
    p.x=cast(float)s.x; p.dx_error=cast(float)(s.x-p.x); p.z=cast(float)s.z; p.dz_error=cast(float)(s.z-p.z);
    p.ground=cast(float)floor_y; p.y=height;
    // Start with the horizon and the other wings in view.
    dx:=s.x-fx; dz:=s.z-fz; len:=sqrt_fn(dx*dx+dz*dz);
    if len>0 { p.yaw=cast(float)acos_fn(dz/len); if dx<0 p.yaw= -p.yaw; }
    c.heading=p.yaw;
    round_last[peer-server_peers.data]=.{}; round_bridge[peer-server_peers.data].ticks=0;
}
round_begin :: () {
    if !net_round.active return;
    if training_on { training_step(); return; }
    if !people_here() {
        round_finish(); // whoever died and left still gets a place
        if net_round.phase!=ROUND_QUEUE round_reset();
        return;
    }
    n:=round_alive();
    if net_round.phase==ROUND_QUEUE && n>=1 { round_phase(ROUND_FORT,round_fort_ticks); fort_cars_open(); }
    if net_round.phase==ROUND_FORT {
        fort_cars_step();
        for *c:net_round_players if server_peers[it_index].session {
            if server_clock>=round_admit[it_index] c.phase=ROUND_FORT;
            server_peers[it_index].fighter.hp=100;
        }
        net_round.remain=cast(u32)n; net_round.teams=cast(u32)round_team_count();
        if panel_waits() { // an admin starts it. Until then there is time to look for the places
            round_deadline=server_clock+PANEL_COUNT; net_round.countdown= -1;
            if n>1 && bot_players()>=bot_wanted(people_here()) && server_clock%4==0 { round_layout(n); if round_warm<n round_warm_next(); }
            return;
        }
        if n<round_needs() || (net_round.size>1 && net_round.teams<2) {
            // Never deploy a team against itself, or a public Solo player
            // against nobody. The countdown starts over with each rival.
            round_deadline=server_clock+round_fort_ticks; net_round.countdown= -1;
            return;
        }
        if server_clock>=round_deadline round_deploy();
        else {
            net_round.countdown=cast(s32)((round_deadline-server_clock+59)/60);
            if server_clock>=round_since+420 || round_fort_ticks<420 {
                round_layout(n);
                left:=cast(int)(round_deadline-server_clock);
                if round_warm<n && (left%6==0 || left<=(n-round_warm)*6) round_warm_next();
            }
            return;
        }
    }
    if net_round.phase<ROUND_LIVE return;
    t:=server_clock-round_since;
    if net_round.phase==ROUND_DONE t=server_clock-round_live_tick; else round_live_tick=round_since;
    seconds:=cast(float64)t/60;
    net_round.seconds=cast(float)seconds;
    supply_step(t);
    if net_round.phase!=ROUND_LIVE return;
    for *c:net_round_players {
        if c.grace && !c.chute c.grace-=1;
    }
    if t%60 return;
    zone:=round_zone(seconds,net_round.seed,net_round.filled!=0);
    for *peer:server_peers if peer.session && peer.fighter.hp>0 {
        c:=*net_round_players[it_index]; f:=*peer.fighter; p:=*peer.player;
        loss,level:=round_gas(*zone,cast(float64)p.x+p.dx_error,cast(float64)p.z+p.dz_error,c.gas);
        c.gas=level;
        if loss<=0 || f.god continue;
        f.hp=cast(float)((cast(float64)f.hp*10-loss*10)/10);
        if f.hp<=0 { f.hp=0; c.reason=CAUSE_GAS; c.killer=0; }
    }
}
round_live_tick:u32;
round_tell :: (e:Round_Feed) {
    net_round.feed[net_round.feed_count%16]=e; net_round.feed_count+=1;
}
round_finish :: () {
    if !net_round.active || net_round.phase!=ROUND_LIVE return;
    if training_on { training_finish(); return; }
    n:=round_alive(); deaths:=0;
    for peer:server_peers if peer.session && peer.fighter.hp<=0 && !net_round_players[it_index].place deaths+=1;
    order:=0;
    for *peer:server_peers {
        c:=*net_round_players[it_index];
        if !peer.session || peer.fighter.hp>0 || c.place continue;
        order+=1;
        id:=cast(u32)it_index+1;
        c.place=cast(u32)(n+deaths-order+1);
        if !c.reason c.reason=CAUSE_WORLD;
        award:u32;
        if c.killer && c.killer!=id && server_peers[c.killer-1].session {
            k:=*net_round_players[c.killer-1];
            c.killer_hp=server_peers[c.killer-1].fighter.hp;
            if net_round.size==1 || k.team!=c.team {
                k.kills+=1; k.points+=round_price(cast(int)c.place,net_round.size); award=FEED_AWARD;
            }
        }
        if c.killer && round_head[it_index] award|=FEED_HEAD;
        tell:Round_Feed=.{killer=c.killer,victim=id,cause=c.reason,award=award};
        round_assist(*tell); round_tell(tell);
    }
    net_round.remain=cast(u32)n;
    done:bool;
    if net_round.size==1 done=n==0 || (n==1 && net_round.initial>1);
    else {
        living:[NET_SLOTS+1]bool; count:=0; leader:u32;
        for peer:server_peers if peer.session && peer.fighter.hp>0 living[net_round_players[it_index].team]=true;
        for t:1..NET_SLOTS if living[t] { count+=1; leader=cast(u32)t; }
        for *c:net_round_players if c.team && !living[c.team] && !c.team_place {
            c.team_place=cast(u32)count+1; if !count c.team_place=0xffffffff;
        }
        net_round.teams=cast(u32)count;
        done=count<=1;
        if count==1 for *c:net_round_players if c.team==leader c.team_place=1;
        if done net_round.winner=leader;
    }
    if !done return;
    for *c:net_round_players if server_peers[it_index].session {
        if server_peers[it_index].fighter.hp>0 {
            c.place=1; if net_round.size==1 { net_round.winner=cast(u32)it_index+1; net_match.winner=net_round.winner; }
        }
        c.phase=ROUND_DONE;
    }
    round_phase(ROUND_DONE,0);
}
round_public :: ()->Round_State {
    r:=net_round;
    if r.phase<ROUND_LIVE || (r.seconds<120 && !r.filled) r.seed=0;
    if r.phase<ROUND_LIVE r.loot=0;
    return r;
}
