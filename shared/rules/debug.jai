// The owner's console, both sides. console.jai reads the keys and draws. The
// commands that change the world travel as item commands and only the server
// carries them out. The next snapshot shows the outcome.
DEBUG_OP :: 23; // Loot_Command.op. entry is a Debug_Command, item and quantity its numbers
Debug_Command :: enum { NONE; NOCLIP; TRAVEL; ITEM; ITEMS; CAR; DUMMY; HIT; RESPAWN; SKIN; PLAYERS; GOD; GIVE; BOT; CLEAR; }
// One tick of flying through everything. Space climbs, C or Ctrl sinks.
FLY_SPEED :: 10.0; FLY_FAST :: 60.0;
fly_step :: (p:*Walker,m:Motion_Input) {
    s:=ifx m.sprint then cast(float)FLY_FAST/60 else cast(float)FLY_SPEED/60;
    sn:=car_sin(p.yaw); cs:=car_cos(p.yaw); up:=car_sin(p.pitch); flat:=car_cos(p.pitch);
    p.x+=s*(m.side*cs-m.forward*sn*flat); p.z+=s*(-m.side*sn-m.forward*cs*flat);
    p.x=car_max(-8000,car_min(8200,p.x)); p.z=car_max(-8400,car_min(7900,p.z));
    p.ground=car_max(-500,car_min(1500,p.ground+p.y+s*m.forward*up)); if m.ctrl p.ground-=s;
    p.y=0; p.vy=0; p.side=0; p.forward=0; p.takeoff=0; p.dx_error=0; p.dz_error=0;
}
// Of a FREEPLAY bot: two guns by item number, vest 0 to 2, helmet 0 to 2, aim
// 0 to 2 and Bot_Manner. The page packs it and freeplay.jai reads it.
free_packed :: (first:u32,second:u32,vest:u32,helmet:u32,aim:u32,manner:u32)->u32 { return first|(second<<8)|(vest<<16)|(helmet<<18)|(aim<<20)|(manner<<22); }
// The weapon in hand: its cell and item, or 0 with empty hands or a grenade.
debug_held :: (f:*Fighter)->u32,u32 {
    c:=cell_active(f); if f.hp<=0 || !c || c>3 || !item_looks[f.cells[c-1]] return 0,0; return c,f.cells[c-1];
}
