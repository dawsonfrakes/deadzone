//
// The rules are the same on both sides. Where the server does more than it can tell to the players, they go through here.
// server/hooks.jai fills this in, and on the computer of a player it stays empty.
//

Server_Part :: struct {
    rider_keyed:   (c:*Vehicle_Frame)->bool;
    supply_wait:   (p:*Walker,f:*Fighter);
    field_took:    (i:int);
    report_player: (id:u32);
    car_strike:    (c:*Car,x:float64,floor_y:float64,z:float64,a:float64,vx:float64,vz:float64);
    vehicle_crash: (state:*Vehicle_Frame,lost:float);
    impact_break:  (key:u32,speed:float,at:V3)->bool;
}
server_part: Server_Part;

on_server     :: ()->bool { return server_part.field_took!=null; }
rider_keyed   :: (c:*Vehicle_Frame)->bool { if !server_part.rider_keyed return false; return server_part.rider_keyed(c); }    // only the server knows what others carry
supply_wait   :: (p:*Walker,f:*Fighter) { if server_part.supply_wait server_part.supply_wait(p,f); else if f.crate_ticks>1 f.crate_ticks-=1; } // the clock goes on, but the lid waits for the server
field_took    :: (i:int) { if server_part.field_took server_part.field_took(i); }
report_player :: (id:u32) { if server_part.report_player server_part.report_player(id); }
car_strike    :: (c:*Car,x:float64,floor_y:float64,z:float64,a:float64,vx:float64,vz:float64) { if server_part.car_strike server_part.car_strike(c,x,floor_y,z,a,vx,vz); }
vehicle_crash :: (state:*Vehicle_Frame,lost:float) { if server_part.vehicle_crash server_part.vehicle_crash(state,lost); }
impact_break  :: (key:u32,speed:float,at:V3)->bool { if !server_part.impact_break return false; return server_part.impact_break(key,speed,at); }
