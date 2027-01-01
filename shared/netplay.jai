//
// One tick of a player, the same on the server and ahead of it on the player's own computer, and what both remember about the match.
//

NET_SLOTS  :: 190;
NET_SOUNDS :: 256;
NET_WINDOW :: 90;

// What a player does in a tick, as it goes over the wire
Net_Move :: struct { side,forward,yaw,pitch:float; buttons,seen:u32; item:Loot_Command; orbit,tilt:float; }

// Whatever broke, in order. cause 0 = vehicle, 1 = projectile, 2 = blast. Only red barrels explode.
Break_Event :: struct { key:u32; x,y,z,speed:float; cause:u32; explosive:bool; }
NET_BREAK_CAP :: PLACEMENT_LIMIT;
net_breaks:[NET_BREAK_CAP]bool;
net_break_events:[NET_BREAK_CAP]Break_Event;
net_break_count,net_break_initial:u32;
net_break_reset :: () {
    for i:0..cast(int)net_break_count-1 net_breaks[net_break_events[i].key]=false;
    net_break_count=0; net_break_initial=0;
}
net_break_append :: (event:Break_Event)->bool {
    if event.key>=NET_BREAK_CAP || net_breaks[event.key] || net_break_count>=NET_BREAK_CAP return false;
    net_breaks[event.key]=true;
    net_break_events[net_break_count]=event;
    net_break_count+=1;
    return true;
}
// The last 64 explosions, and everything that was thrown and still lies or flies
Blast_Event :: struct { x,y,z,power:float; kind,tick,surface:u32; }
Frag_State :: struct { x,y,z,vx,vy,vz:float; owner,age,last_contact,kind,phase,spin,serial:u32; } // age restarts when it opens
net_explosions:[64]Blast_Event;
net_explosion_count,net_explosion_initial:u32;
net_fragments:[64]Frag_State;
net_frag_count:u32;
// The last rounds launched, for their tracers. stop is how far each one got, in 64ths of a tick from its launch.
Round_Row :: struct { x,y,z,vx,vy,vz:float; tick:u32; stop:u16; weapon,arrow:u8; }
ROUND_FLYING :: 0xffff;
net_rounds:[128]Round_Row;
net_round_rows:u32; // how many so far

server_clock:u32;            // ticks since the server began. On the computer of a player, those of the last news
net_match:Match_State;
net_names:[NET_SLOTS][24]u8;
net_tiers:[NET_SLOTS]u8;

net_pack :: (a:Game_Actions,v:Vehicle_Action)->u32 {
    bits:=(a.slot<<18)|((cast(u32)v.seat)<<20);
    if a.equip_frag bits|=0x80000000;
    if a.trigger bits|=64;
    if a.reload bits|=128;
    if a.aim bits|=256;
    if a.bandage bits|=512;
    if a.kit bits|=1024;
    if a.respawn bits|=2048;
    if a.interact bits|=4096;
    if v.interact bits|=8192;
    if v.engine bits|=16384;
    if v.siren bits|=32768;
    if v.horn bits|=65536;
    if v.handbrake bits|=131072;
    return bits;
}
net_unpack :: (bits:u32)->Game_Actions,Vehicle_Action {
    a:Game_Actions; v:Vehicle_Action;
    a.equip_frag=(bits&0x80000000)!=0;
    a.trigger=(bits&64)!=0;
    a.reload=(bits&128)!=0;
    a.aim=(bits&256)!=0;
    a.bandage=(bits&512)!=0;
    a.kit=(bits&1024)!=0;
    a.respawn=(bits&2048)!=0;
    a.interact=(bits&4096)!=0;
    v.interact=(bits&8192)!=0;
    v.engine=(bits&16384)!=0;
    v.siren=(bits&32768)!=0;
    v.horn=(bits&65536)!=0;
    v.handbrake=(bits&131072)!=0;
    a.slot=(bits>>18)&3; v.seat=cast(u8)((bits>>20)&7);
    return a,v;
}
net_encode :: (m:Motion_Input)->Net_Move {
    r:Net_Move;
    r.side=m.side; r.forward=m.forward; r.yaw=m.yaw; r.pitch=m.pitch; r.seen=m.seen; r.orbit=m.orbit; r.tilt=m.tilt;
    if m.sprint r.buttons|=1;
    if m.crouch r.buttons|=2;
    if m.prone r.buttons|=4;
    if m.jump r.buttons|=8;
    if m.first_person r.buttons|=16;
    if m.ctrl r.buttons|=32;
    return r;
}
net_valid :: (m:Net_Move)->bool {
    bits:=cast(*u32)*m;
    for i:0..3 if (bits[i]&0x7f800000)==0x7f800000 return false;
    if !(m.orbit>= -3.2 && m.orbit<=3.2 && m.tilt>= -3.2 && m.tilt<=3.2) return false;
    return ((m.buttons>>20)&7)<=5 && m.side>= -1 && m.side<=1 && m.forward>= -1 && m.forward<=1 &&
           m.pitch>= -1.571 && m.pitch<=1.571 && m.yaw>= -10000 && m.yaw<=10000;
}
net_decode :: (r:Net_Move)->Motion_Input {
    m:Motion_Input;
    m.side=r.side; m.forward=r.forward; m.yaw=r.yaw; m.pitch=r.pitch; m.seen=r.seen; m.orbit=r.orbit; m.tilt=r.tilt;
    m.sprint=(r.buttons&1)!=0; m.crouch=(r.buttons&2)!=0;
    m.prone=(r.buttons&4)!=0; m.jump=(r.buttons&8)!=0;
    m.first_person=(r.buttons&16)!=0; m.ctrl=(r.buttons&32)!=0;
    return m;
}
// Where a place of the map is, for whoever comes in without a round
net_spawn :: (index:int)->Walker {
    p:Walker; t:=*towns[0];
    p.x=t.x+2*cast(float)(index%16); p.z=t.z+2*cast(float)(index/16); p.yaw=0; p.pitch= -0.07;
    p.ground=walk_ground(p.x,p.z,0);
    if net_patch {
        walk_visit(net_patch,p.x,p.z,p.ground);
        p.ground=cast(float)walk_height(p.x,p.z,p.ground+0.35,p.ground);
    }
    return p;
}
// The mover's collision window. The authority selects one per peer.
net_patch:*Walk_Patch;
net_floor :: (x:float,z:float,level:float)->float {
    y:=walk_ground(x,z,level);
    if net_patch { walk_visit(net_patch,x,z,level); y=cast(float)walk_height(x,z,level,y); }
    return y;
}
net_step :: (p:*Walker,input:Motion_Input,hold:Walk_Hold=.{}) {
    if net_patch walk_visit(net_patch,p.x,p.z,p.ground+p.y); else walk_world=null;
    walk_tick(p,input,hold);
}
net_act :: (p:*Walker,f:*Fighter,m:Motion_Input,a:Game_Actions)->bool {
    if net_patch walk_visit(net_patch,p.x,p.z,p.ground+p.y); else walk_world=null;
    look:=m; look.yaw+=f.drift;
    cmd:=walk_look(p,look,f.reload_ticks>0); cmd.aim=a.aim;
    pick:=fighter_pick(f,p,a); if !f.fly walk_leap(p,cmd,pick);
    fired:=fighter_act(f,p,m,a,pick);
    if f.fly { fly_step(p,m); return fired; }
    walk_stride(p,cmd,sight_hold(f,p));
    return fired;
}
