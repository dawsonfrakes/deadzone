// Authority side of bullet contacts and hit confirmations. Contacts wait for
// the shell's damage, because a prop that breaks under the round is silent.
Bullet_Note :: struct { point,normal:V3; tag:int; flags,owner:u8; key:u32; } // key is placement plus one
bullet_notes:[64]Bullet_Note;
bullet_note_count:int;
bullet_add :: (r:*Flying_Round,point:V3,normal:V3,tag:int,vehicle:bool,key:u32=0) {
    if bullet_note_count==bullet_notes.count return;
    flags:u8; if r.arrow flags|=8; // arrows have their own contact sounds
    if vehicle flags|=1;
    if r.weapon==2 flags|=2;
    if r.weapon==GUN_HUNT || r.weapon==GUN_MAGNUM flags|=4;
    bullet_notes[bullet_note_count]=.{point,normal,tag,flags,cast(u8)r.owner,key}; bullet_note_count+=1;
}
// town.sweep. Doors are wood, a vehicle is metal and any destructible prop is
// concrete except a barrel.
bullet_contact :: (r:*Flying_Round,start:V3,point:V3,owner:u32,vehicle:bool,door:bool) {
    if point[1]<walk_ground(point[0],point[2],-10000)-0.05 { bullet_ground(r,start,prop_sub(point,start)); return; }
    dir:=frag_unit(prop_sub(point,start)); normal:V3=.[-dir[0],-dir[1],-dir[2]];
    if vehicle { bullet_add(r,point,normal,5,true); return; }
    if door { bullet_add(r,point,normal,4,false); return; }
    if owner && cover_table.kind[owner-1] {
        tag:=1; if cover_table.kind[owner-1]==1 && fixed_props[fixed_lookup[owner-1]-1].barrel tag=5;
        bullet_add(r,point,normal,tag,false,owner); return;
    }
    tag:=0; tag,normal=contact_surface(point,dir);
    bullet_add(r,point,normal,tag,false);
}
contact_surface :: (point:V3,dir:V3)->int,V3 {
    normal:V3=.[-dir[0],-dir[1],-dir[2]];
    hit:=surface_ray(prop_add(point,dir,-0.06),.[0.12*dir[0],0.12*dir[1],0.12*dir[2]],false);
    if hit.found normal=hit.normal;
    if hit.tag==1 && normal[1]>0.99 {
        // world.impactTag. The Fort pool shares its plane with the terrain.
        wet:=surface_ray(prop_add(point,.[0,1,0],0.0001),.[0,-0.0002,0]);
        if wet.tag==10 || wet.tag==11 hit.tag=wet.tag;
    }
    return hit.tag,normal;
}
// First crossing of the terrain on a flight segment that ended below it.
bullet_ground :: (r:*Flying_Round,start:V3,delta:V3) {
    steps:=cast(int)car_max(walk_abs(delta[0]),walk_abs(delta[2]))+1; lo,hi:float; hi=1;
    for i:1..steps {
        f:=cast(float)i/cast(float)steps; p:=prop_add(start,delta,f);
        if p[1]<=walk_ground(p[0],p[2],-10000) { hi=f; lo=f-1/cast(float)steps; break; }
    }
    for 1..9 {
        mid:=(lo+hi)*0.5; p:=prop_add(start,delta,mid);
        if p[1]<=walk_ground(p[0],p[2],-10000) hi=mid; else lo=mid;
    }
    p:=prop_add(start,delta,hi); y:=walk_ground(p[0],p[2],p[1]);
    hit:=surface_ray(.[p[0],y+0.06,p[2]],.[0,-0.12,0]);
    normal:=hit.normal; if !hit.found normal=.[0,1,0];
    bullet_add(r,.[p[0],y,p[2]],normal,hit.tag,false);
}

// ballistics.lua resolve. One cue per shell and victim, breaks first. A piece
// that survives waits one tick for the rest of the shell.
Hit_Note :: struct {
    shot,owner,weapon,victim,life:u32;
    cue,told:u8;              // Hit_Cue now and already confirmed
    fresh,pending,open,head:bool;
    amount:float; at:V3;
}
hit_notes:[64]Hit_Note;
hit_note_next:int;
hit_cue :: (before:*Fighter,after:*Fighter,weapon:u32,region:int)->u8 {
    if !weapon return 0;
    if region==2 {
        if !before.helmet return 3;
        if weapon==2 && after.helmet return 4;
        return 6;
    }
    if before.vest>0 { if after.vest>0 return 2; return 5; }
    return 0;
}
hit_add :: (r:*Flying_Round,victim:u32,before:*Fighter,after:*Fighter,region:int) {
    h:*Hit_Note;
    for *n:hit_notes if n.open && n.shot==r.shot && n.victim==victim && n.life==after.life { h=n; break; }
    if !h {
        h=*hit_notes[hit_note_next]; hit_note_next=(hit_note_next+1)%hit_notes.count;
        h.*=.{}; h.open=true; h.shot=r.shot; h.owner=r.owner; h.weapon=r.weapon; h.victim=victim; h.life=after.life;
    }
    if !h.fresh && !h.pending { h.cue=0; h.amount=0; h.head=false; }
    if !h.fresh h.at=.[r.x,r.y,r.z];
    h.fresh=true; h.amount+=before.hp-after.hp; if region==2 h.head=true;
    cue:=hit_cue(before,after,r.weapon,region); if cue>h.cue h.cue=cue;
}
// Call after every shell's pellets have moved for this tick.
shell_sounds :: (shot:u32,flying_on:bool) {
    for i:0..bullet_note_count-1 {
        b:=*bullet_notes[i];
        if b.key && net_breaks[b.key-1] continue;
        n:[3]s8; for k:0..2 n[k]=cast(s8)(b.normal[k]*127);
        sound_push(.{b.point[0],b.point[1],b.point[2],0,SOUND_IMPACT,cast(u8)b.tag,b.flags,b.owner,0,n,b.key});
    }
    bullet_note_count=0;
    for *h:hit_notes if h.open && h.shot==shot {
        if h.fresh || h.pending {
            waited:=h.pending; h.pending=false; h.fresh=false;
            alive:=server_peers[h.victim-1].session && server_peers[h.victim-1].fighter.hp>0;
            if (h.cue==2 || h.cue==4 || h.cue==5) && !waited && flying_on && alive h.pending=true;
            else {
                if !h.cue && !h.head && h.amount>0 h.cue=1;
                if h.owner round_harm(h.victim,h.owner,h.amount,true);
                if h.cue && (h.weapon!=2 || h.cue>h.told) {
                    h.told=h.cue;
                    sound_push(.{h.at[0],h.at[1],h.at[2],0,SOUND_HIT,h.cue,ifx gun_bow(h.weapon) then cast(u8)8 else cast(u8)0,cast(u8)h.owner,cast(u8)h.victim,.[0,0,0],0});
                }
                h.cue=0;
            }
        }
        if !flying_on h.open=false;
    }
}
