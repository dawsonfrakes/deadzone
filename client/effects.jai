//
// Smoke, fire, sparks, blood, tracers and holes. A puff knows when it was born and where it went, so that a picture works out
// the rest and nothing has to be stepped. The sheet is out of .pack/bake_bodies.py, with eight by eight frames for each kind.
//

FX_DUST :: 0; FX_SMOKE :: 1; FX_GAS :: 2; FX_BLOOD :: 3; FX_FLAME :: 4; FX_FIREBALL :: 5; FX_MUZZLE :: 6; FX_SPARKS :: 7; FX_STREAK :: 8;
Puff :: struct {
    at,speed: Vector3; born,life: float;
    small,wide: float;                 // how wide at first and at last
    turn,spin,pull,drag: float;        // pull is how fast it falls faster
    color: Vector4; glow: float;
    kind: u8; from,to: u8;             // frames
}
PUFFS :: 3000;
puffs: [PUFFS] Puff; puff_next: int;
fx_picture,fx_shader: s32;
fx_seed: int=7;
fx_roll :: (low:float,high:float)->float { fx_seed=fx_seed*48271%2147483647; return low+(high-low)*cast(float)(fx_seed%100003)/100003; }
fx_way :: ()->Vector3 { a:=fx_roll(0,6.283185); y:=fx_roll(-1,1); r:=sqrt(1-y*y); return .{r*cos(a),y,r*sin(a)}; }
to3 :: (v:V3)->Vector3 { return .{v[0],v[1],v[2]}; }
from3 :: (v:Vector3)->V3 { return .[v.x,v.y,v.z]; }
puff_add :: (p:Puff) { q:=*puffs[puff_next]; puff_next=(puff_next+1)%PUFFS; q.*=p; if q.born==0 q.born=time; if !q.to && q.kind<8 q.to=63; }

// This picture's cards, sorted from far to near
fx_cards: [CARD_PUFFS] Card_Puff; fx_far: [CARD_PUFFS] s16; fx_count: int;
fx_many: [1025] s32;
card_add :: (c:Card_Puff,nearer:float=0) {
    if fx_count>=CARD_PUFFS return; d:=length((c.a+ifx c.soft>1.5 then c.a else c.b)*0.5-camera.position)-nearer; if d>3000 return;
    fx_cards[fx_count]=c; fx_far[fx_count]=cast(s16)clamp(cast(int)(sqrt(max(d,0))*18.6),0,1023); fx_count+=1;
}
// One frame of the sheet on a square that turns to the eye
card_square :: (kind:int,frame:int,at:Vector3,wide:float,turn:float,color:Vector4,glow:float=0) {
    u:=cast(float)((kind%4)*8+frame%8)/32; v:=cast(float)((kind/4)*8+frame/8)/16;
    card_add(.{a=at,b=at,wide=wide,turn=turn,color=color,from=.{u+0.0004,v+0.0008},to=.{u+0.03085,v+0.0617},glow=glow});
}
card_streak :: (a:Vector3,b:Vector3,wide:float,color:Vector4,glow:float) { card_add(.{a=a,b=b,wide=wide,color=color,glow=glow,soft=1}); }

Mark :: struct { at,up:Vector3; wide,turn,born,dark:float; key:u32; }
fx_marks: [192] Mark; mark_next: int;
mark_add :: (at:Vector3,up:Vector3,wide:float,dark:float,key:u32=0) { fx_marks[mark_next]=.{at,up,wide,fx_roll(0,6.28),time,dark,key}; mark_next=(mark_next+1)%192; }
MARK_LIFE :: 100.0;

Flash :: struct { at,color:Vector3; reach,born,life:float; }
flashes: [24] Flash; flash_next: int;
flash_add :: (at:Vector3,color:Vector3,reach:float,life:float) { flashes[flash_next]=.{at,color,reach,time,life}; flash_next=(flash_next+1)%24; }

// Doors, wheels and brass that fly and come to rest
Piece :: struct { at,speed,spin:Vector3; q:Quat; model:s16; born,life:float; brass,rang:bool; }
pieces: [96] Piece; piece_next: int;
piece_add :: (model:s16,at:Vector3,speed:Vector3,life:float,brass:bool) { if model<0 return; pieces[piece_next]=.{at,speed,fx_way()*fx_roll(3,11),axis_q(fx_roll(0,6.28),1),model,time,life,brass,false}; piece_next=(piece_next+1)%96; }
pieces_draw :: () {
    dt:=min(delta,0.05);
    for *p:pieces {
        age:=time-p.born; if !p.born || age<0 || age>p.life continue;
        if length(p.speed)>0.05 {
            p.speed.y-=9.8*dt; next:=p.at+p.speed*dt; rest:float=ifx p.brass then 0.01 else 0.25;
            if p.speed.y<0 { floor_y:=fx_floor(next.x,next.y,next.z); if next.y<floor_y+rest { next.y=floor_y+rest; if p.brass && !p.rang { p.rang=true; if length(next-camera.position)<6 sound_near("click",next,8,0.10,2.6); } p.speed=.{p.speed.x*0.45,-p.speed.y*0.32,p.speed.z*0.45}; p.spin*=0.5; if length(p.speed)<0.5 { p.speed=.{}; p.spin=.{}; } } }
            p.at=next; s:=length(p.spin)*dt; if s>0.0001 { w:=p.spin*(sin(s*0.5)/length(p.spin)); turn:Quat=.[w.x,w.y,w.z,cos(s*0.5)]; p.q=compose_q(turn,p.q); }
        }
        thing_add(p.model,from3(p.at),p.q,.NEAR);
    }
}
fx_floor :: (x:float,y:float,z:float)->float { walk_visit(*net_client_patch,x,z,y); return walk_ground(x,z,y+0.3); }

//
// What makes them
//

GROUND_DUST :: Vector4.{0.95,0.86,0.72,0.8}; PALE_DUST :: Vector4.{0.95,0.95,0.92,0.75};
// What a bullet throws up. The surfaces are those of surface_under().
fx_impact :: (surface:int,flags:u8,at:Vector3,up:Vector3,key:u32) {
    d:=length(at-camera.position); if d>220 return; heavy:=ifx flags&4 then 1.5 else 1.0; out:=at+up*0.03; many:=ifx d<60 then 7 else 3;
    if surface=={
        case 10; #through;
        case 11; for 0..many*2 puff_add(.{at=out,speed=(up*fx_roll(1.5,4.5)+fx_way()*0.8)*heavy,life=fx_roll(0.3,0.6),small=0.012,wide=0.03,pull=9.8,color=.{0.8,0.9,0.95,0.7},kind=FX_STREAK}); puff_add(.{at=out,speed=up*1.2,life=0.6,small=0.4,wide=1.2*heavy,kind=FX_DUST,from=12,color=.{0.85,0.95,1,0.7}}); return;
        case 1; puff_add(.{at=out,speed=up*1.1,life=0.8,small=0.35,wide=0.9*heavy,turn=fx_roll(-0.5,0.5),kind=FX_SMOKE,from=16,color=PALE_DUST,drag=2}); for 0..many puff_add(.{at=out,speed=(up*fx_roll(1,4)+fx_way()*1.5)*heavy,life=fx_roll(0.2,0.5),small=0.012,wide=0.008,pull=9.8,color=.{0.7,0.68,0.62,1},kind=FX_STREAK});
        case 2; #through;
        case 3; puff_add(.{at=out,speed=up*1.3,life=0.9,small=0.5,wide=1.3*heavy,kind=FX_DUST,from=14,color=GROUND_DUST,drag=2}); for 0..many puff_add(.{at=out,speed=(up*fx_roll(1.5,4.5)+fx_way())*heavy,life=fx_roll(0.3,0.7),small=0.02,wide=0.012,pull=9.8,color=.{0.26,0.18,0.11,1},kind=FX_STREAK});
        case 4; #through;
        case 12; puff_add(.{at=out,speed=up*0.8,life=0.6,small=0.25,wide=0.6*heavy,kind=FX_SMOKE,from=18,color=.{0.85,0.70,0.5,0.6},drag=2}); for 0..many puff_add(.{at=out,speed=(up*fx_roll(1,3.5)+fx_way()*1.3)*heavy,life=fx_roll(0.3,0.7),small=0.016,wide=0.012,pull=9.8,color=.{0.62,0.43,0.24,1},kind=FX_STREAK});
        case; for 0..many*2 puff_add(.{at=out,speed=(up*fx_roll(1.5,6)+fx_way()*2.2)*heavy,life=fx_roll(0.12,0.38),small=0.014,wide=0.006,pull=9.8,color=.{1,0.72,0.35,1},glow=3,kind=FX_STREAK}); puff_add(.{at=out,life=0.07,small=0.2,wide=0.3*heavy,turn=fx_roll(0,6),kind=FX_MUZZLE,from=0,to=10,color=.{1,0.9,0.7,1},glow=1.5});
    }
    if flags&25 return; sizes:=float.[0.06,0.07,0.07,0.045,0.035]; mark_add(at,up,sizes[min(max(surface,1),5)-1]*2*ifx flags&4 then 1.4 else 1.0,0.9,key);
}
fx_flesh :: (at:Vector3) {
    if length(at-camera.position)>150 return;
    for 0..1 puff_add(.{at=at,speed=fx_way()*0.5,life=0.45,small=0.35,wide=0.75,turn=fx_roll(0,6.28),kind=FX_BLOOD,from=6,to=50,color=.{0.85,0.5,0.5,1},pull=1.5});
    for 0..6 puff_add(.{at=at,speed=fx_way()*1.6+Vector3.{0,0.8,0},life=fx_roll(0.25,0.55),small=0.012,wide=0.02,pull=9.8,color=.{0.36,0.02,0.02,1},kind=FX_STREAK});
}
fx_blast :: (at:Vector3,car:bool,wet:bool) {
    flash_add(at+Vector3.{0,1,0},.{90,55,25},45,0.35); size:=ifx car then 1.5 else 1.0;
    for i:0..9 { w:=fx_way(); w.y=abs(w.y); puff_add(.{at=at+Vector3.{0,0.5,0},speed=w*fx_roll(3,9)*size,life=fx_roll(0.35,0.75),small=2.2*size,wide=6*size,turn=fx_roll(0,6.28),drag=4,kind=FX_FIREBALL,from=8,color=.{1,1,1,1},glow=1.2}); }
    for i:0..13 { w:=fx_way(); w.y=abs(w.y)*1.4+0.3; puff_add(.{at=at+Vector3.{0,0.8,0},speed=w*fx_roll(2,6)*size,life=fx_roll(2.5,5.5),small=2.5*size,wide=8.5*size,turn=fx_roll(0,6.28),spin=fx_roll(-0.3,0.3),drag=1.3,pull= -0.5,kind=FX_SMOKE,from=14,color=.{0.30,0.29,0.28,0.85}}); }
    for i:0..11 { a:=0.5236*cast(float)i; puff_add(.{at=at+Vector3.{0,0.2,0},speed=Vector3.{cos(a),0.1,sin(a)}*fx_roll(6,11),life=fx_roll(0.9,1.8),small=1.5,wide=5,drag=3,kind=FX_DUST,from=12,color=ifx wet then Vector4.{0.8,0.9,1,0.8} else GROUND_DUST}); }
    for 0..26 puff_add(.{at=at+Vector3.{0,0.3,0},speed=(fx_way()+Vector3.{0,0.9,0})*fx_roll(6,17),life=fx_roll(0.5,1.3),small=0.05,wide=0.015,pull=9.8,drag=0.6,color=.{1,0.68,0.3,1},glow=3,kind=FX_STREAK});
    if !wet { t,up:=land_ray(.[at.x,at.y+1,at.z],.[0,-3,0],1); if t<1 mark_add(.{at.x,at.y+1-3*t,at.z},to3(up),ifx car then 5.5 else 3.6,0.85); }
}
fx_pieces :: (kind:u32,at:V3) { if kind<1 || kind>4 return; for m:part_models[kind] if m>0 { w:=fx_way(); piece_add(m,to3(at)+w*0.6+Vector3.{0,1.1,0},Vector3.{w.x*6,fx_roll(5,10),w.z*6},fx_roll(9,14),false); } }
// Of wood, glass or wire. The pieces are streaks.
fx_broken :: (at:Vector3,kind:u32,pane:bool) {
    if length(at-camera.position)>140 return; color:=Vector4.{0.55,0.38,0.22,1}; if pane color=.{0.75,0.88,0.9,0.75}; else if kind==5 || kind==6 || kind==1 color=.{0.45,0.45,0.45,1};
    for 0..22 puff_add(.{at=at+fx_way()*0.45,speed=fx_way()*fx_roll(0.8,3.2)+Vector3.{0,1,0},life=fx_roll(0.5,1.1),small=ifx pane then 0.03 else 0.06,wide=0.03,pull=9.8,color=color,kind=FX_STREAK});
    if !pane puff_add(.{at=at,speed=.{0,0.4,0},life=1.1,small=0.8,wide=2.2,kind=FX_DUST,from=14,color=GROUND_DUST,drag=2});
}
// At a muzzle, just after it was drawn
fx_shot :: (id:u32,gun:u32,at:Vector3,way:Vector3,own:bool) {
    if gun<1 || gun>CALIBERS return; size:=ifx gun==GUN_SG then 0.75 else ifx gun==GUN_HUNT then 0.7 else ifx gun>=GUN_MAGNUM then 0.42 else 0.55; if own && eyes_shown size*=0.55;
    if scope_shown && own return;
    puff_add(.{at=at+way*0.06,life=0.055,small=size,wide=size*1.25,turn=fx_roll(0,6.28),kind=FX_MUZZLE,from=0,to=12,color=.{1,0.92,0.75,1},glow=2});
    puff_add(.{at=at+way*0.15,speed=way*1.6+Vector3.{0,0.35,0},life=fx_roll(0.4,0.8),small=0.12,wide=ifx gun==GUN_SG then 1.1 else 0.55,drag=3,kind=FX_SMOKE,from=20,color=.{0.9,0.9,0.9,0.28},turn=fx_roll(0,6.28)});
    flash_add(at+way*0.3,.{7,5,2.6},9,0.06);
    if gun==GUN_MAGNUM || gun==GUN_SG return; side:=normalize(cross(way,Vector3.{0,1,0})); piece_add(bullet_model,at-way*spec_back(gun)+side*0.04,side*fx_roll(1.6,2.6)+Vector3.{0,fx_roll(1.2,2.2),0},6,true);
}
spec_back :: (gun:u32)->float { return gun_specs[gun-1].z*0.75; }

//
// What burns or smokes by itself. Nothing is remembered: where each part is follows from the clock.
//

still_roll :: (key:u32,k:int)->float { n:=(key*2654435761)^(cast(u32)k*2246822519); n=(n^(n>>15))*2654435769; n=n^(n>>13); return cast(float)(n&0xffff)/65535; }
// Flames on a place as wide as this
fire_cards :: (key:u32,at:V3,wide:float,count:int,tall:float,fade:float) {
    for i:0..count-1 {
        a:=still_roll(key,i*3)*6.283185; r:=sqrt(still_roll(key,i*3+1))*wide; t:=time*(0.9+0.5*still_roll(key,i*3+2))+still_roll(key,i)*9; frame:=cast(int)(t*26)%56; size:=tall*(0.7+0.6*still_roll(key,i*5+2));
        x:=at[0]+r*sin(a); z:=at[2]+r*cos(a); card_square(FX_FLAME,frame,.{x,at[1]+size*0.30,z},size,0,.{1,1,1,fade},0.9);
    }
}
// A column that rises and widens
smoke_cards :: (key:u32,at:V3,count:int,high:float,small:float,wide:float,color:Vector4) {
    for i:0..count-1 { along:=time*0.16+cast(float)i/cast(float)count; n:=cast(int)floor(along); part:=along-cast(float)n; k:=i*97+n*31; x:=(still_roll(key,k)-0.5)*small+part*part*high*0.25; z:=(still_roll(key,k+1)-0.5)*small;
        c:=color; c.w*=min(part*8,1)*(1-part); card_square(FX_SMOKE,18+cast(int)(part*14),.{at[0]+x,at[1]+part*high,at[2]+z},small+(wide-small)*part,still_roll(key,k+2)*6.28+part,c); }
}
// A cloud that stays: smoke and gas grenades
cloud_cards :: (key:u32,at:V3,reach:float,age:float,life:float,count:int,size:float,color:Vector4) {
    open:=1-exp(-age/1.6); gone:=clamp((life-age)/4,0,1);
    for i:0..count-1 {
        a:=still_roll(key,i*4)*6.283185+time*0.05*(still_roll(key,i*4+3)-0.5); r:=sqrt(still_roll(key,i*4+1))*reach*open; y:=still_roll(key,i*4+2); h:=y*reach*0.5*open*(1-0.5*r/reach); breath:=1+0.08*sin(time*0.7+cast(float)i);
        c:=color; c.w*=gone*min(age*2,1)*(0.75+0.25*still_roll(key,i*7)); light:=0.82+0.18*y; c.x*=light; c.y*=light; c.z*=light;
        card_square(FX_SMOKE,24+i%8,.{at[0]+r*sin(a),at[1]+0.7+h,at[2]+r*cos(a)},size*(0.5+0.5*open)*breath,a+time*0.06*(ifx i%2 then 1.0 else -1.0),c);
    }
}
lasting_draw :: () {
    _a,b,_f:=view_pair();
    if b for i:0..cast(int)b.frag_count-1 {
        g:=*b.frags[i]; at:V3=.[g.x,g.y,g.z]; d:=v_len(v_add(at,from3(camera.position),-1)); if d>600 continue; near:=d<120; age:=cast(float)g.age/60;
        if g.kind==1 && !g.phase { fire_cards(g.serial,at,0.02,1,0.45,1); draw_light(to3(at),.{2,1.1,0.4},5); continue; }
        if !g.phase continue;
        if g.kind==1 {
            fade:=clamp(15-age,0,1)*min(age*6,1); for k:0..ifx near then 21 else 9 { a:=still_roll(g.serial,k)*6.283185; r:=sqrt(still_roll(g.serial,k+50))*4.2; x:=at[0]+r*sin(a); z:=at[2]+r*cos(a); y:=at[1]; if near { y=fx_floor(x,at[1],z); if abs(y-at[1])>2 continue; } fire_cards(g.serial+cast(u32)k*7919,.[x,y,z],0.3,ifx near then 2 else 1,1.5,fade); }
            smoke_cards(g.serial,v_add(at,.[0,1,0]),7,8,2,5,.{0.16,0.15,0.14,0.5*fade}); flicker:=0.8+0.2*sin(time*17)*sin(time*11); draw_light(.{at[0],at[1]+1.2,at[2]},Vector3.{16,8,3}*(flicker*fade),16);
        } else if g.kind==2 cloud_cards(g.serial,at,7,age,15,ifx near then 64 else 34,4.6,.{0.62,0.72,0.30,0.55});
        else cloud_cards(g.serial,at,8,age,19,ifx near then 90 else 50,5.4,.{1.7,1.7,1.72,0.9});
    }
    for i:0..view_car_count-1 {
        c:=*view_cars[i]; at:V3=.[c.x,c.y+1,c.z]; d:=v_len(v_add(at,from3(camera.position),-1)); if d>700 || c.damage<65000 continue; key:=cast(u32)c.id*977; nose:V3=.[c.x-sin(c.angle)*1.3,c.y+1.1,c.z-cos(c.angle)*1.3];
        if c.damage>=100000 { old:=cast(float)c.wreck_ticks/60; fade:=clamp(1-(old-3)/3,0,1); if fade>0 { fire_cards(key,.[c.x,c.y+0.3,c.z],1.5,9,2.2,fade); draw_light(.{c.x,c.y+1.5,c.z},Vector3.{18,9,3.4}*(fade*(0.8+0.2*sin(time*15+c.x))),18); } smoke_cards(key,at,10,14,2.2,7,.{0.12,0.11,0.11,0.75*clamp(1-(old-5)/5,0,1)}); }
        else if c.damage>=80000 { fire_cards(key,nose,0.6,4,1.1,1); smoke_cards(key,nose,8,9,1,4,.{0.14,0.13,0.13,0.7}); draw_light(to3(nose),.{7,3.6,1.3},9); }
        else smoke_cards(key,nose,5,5,0.5,2,.{0.75,0.75,0.75,0.35});
    }
}
// Bullets are seen as they fly
tracers_draw :: () {
    eye:=from3(camera.position);
    for *r:net_rounds {
        if r.arrow continue; speed:=sqrt(r.vx*r.vx+r.vy*r.vy+r.vz*r.vz); if speed<1 continue; tail:=min(0.82/speed,0.003)*60; age:=round_age(r,tail); if age<0 continue;
        a:=max(age-tail,0); b:=age+0.03; if r.stop!=ROUND_FLYING b=min(b,cast(float)r.stop/64); if b<=a continue;
        from,_u:=round_at_age(r,a); to,_w:=round_at_age(r,b); long:=v_len(v_add(to,from,-1)); d:=v_len(v_add(from,eye,-1)); if d<=0.6 || d>1000 || long<0.001 continue;
        light:=min(min(1,(d-0.6)/2),long/0.45)*0.7; card_streak(to3(from),to3(to),0.022*max(1,d/45)*min(1,d/5),.{1,0.86,0.6,light},2.2);
    }
}
// The gas of the match stands like a wall, and hangs about inside
gas_draw :: () {
    if !net_round.active || net_round.training || !net_id || net_round_players[net_id-1].phase<ROUND_LIVE return; g:=round_public_zone(); if !g.known return;
    eye:=camera.position; color:=Vector4.{1.02,1.0,0.50,0.5}; drift:=time*0.02;
    if round_exposed(*g,eye.x,eye.z) || (g.r>0 && abs(sqrt(cast(float)((eye.x-g.x)*(eye.x-g.x)+(eye.z-g.z)*(eye.z-g.z)))-cast(float)g.r)<60) {
        x0:=cast(int)floor(eye.x/11); z0:=cast(int)floor(eye.z/11);
        for j:-5..5 for i:-5..5 { k:=cast(u32)((x0+i)*7919+(z0+j)*104729+500000000); x:=cast(float)(x0+i)*11+still_roll(k,0)*9+2*sin(drift*9+still_roll(k,1)*6); z:=cast(float)(z0+j)*11+still_roll(k,2)*9; if !round_exposed(*g,x,z) continue;
            d:=sqrt((x-eye.x)*(x-eye.x)+(z-eye.z)*(z-eye.z)); c:=color; c.w=0.75*clamp((55-d)/15,0,1)*clamp((d-2)/5,0,1); if c.w>0 card_square(FX_SMOKE,24+cast(int)(k%8),.{x,cast(float)round_terrain(x,z)+1.5+2.5*still_roll(k,3),z},17,still_roll(k,4)*6.28+drift,c); }
    }
    if g.r<=0 return; r:=cast(float)g.r; n:=clamp(cast(int)(6.283185*r/24),16,480);
    for i:0..n-1 for row:0..2 {
        k:=cast(u32)(i*3+row); a:=6.283185*(cast(float)i+0.5*cast(float)(row%2))/cast(float)n+0.002*sin(drift*13+cast(float)i); x:=cast(float)g.x+r*sin(a); z:=cast(float)g.z+r*cos(a); d:=sqrt((x-eye.x)*(x-eye.x)+(z-eye.z)*(z-eye.z)); if d>2600 continue;
        size:=min(62,4*r+10); c:=color; c.w=0.95*clamp((d-20)/60,0,1); if c.w<=0 continue; y:=cast(float)round_terrain(x,z); card_square(FX_SMOKE,24+cast(int)(k%8),.{x,y+size*(0.10+0.24*cast(float)row),z},size,still_roll(k,1)*6.28+drift*(ifx k&2 then 2.0 else -2.0),c,0);
    }
    // Close by it is finer
    a0:=atan2(eye.x-cast(float)g.x,eye.z-cast(float)g.z); part:=7/r; if r<12 part=0.5;
    for i:-16..16 for row:0..2 {
        m:=cast(int)floor(a0/part)+i; k:=cast(u32)(m*3+row+900000); a:=(cast(float)m+still_roll(k,0))*part; x:=cast(float)g.x+(r+2)*sin(a); z:=cast(float)g.z+(r+2)*cos(a); d:=sqrt((x-eye.x)*(x-eye.x)+(z-eye.z)*(z-eye.z)); c:=color; c.w=0.85*clamp((110-d)/40,0,1)*clamp((d-2)/5,0,1); if c.w<=0 continue;
        card_square(FX_SMOKE,24+cast(int)(k%8),.{x,cast(float)round_terrain(x,z)+1+5*cast(float)row+2*still_roll(k,2),z},12,still_roll(k,1)*6.28+drift*3,c);
    }
}
// Drops from the wounded
blood_when: [NET_SLOTS+1] float;
blood_drip :: (id:u32,f:*Fighter,at:V3) {
    if !f.bleed || f.hp<=0 || time<blood_when[id] return; blood_when[id]=time+0.5/cast(float)min(f.bleed,3);
    if length(to3(at)-camera.position)>60 return; puff_add(.{at=.{at[0]+fx_roll(-0.15,0.15),at[1]+1.1,at[2]+fx_roll(-0.15,0.15)},speed=fx_way()*0.3,life=0.5,small=0.02,wide=0.02,pull=9.8,color=.{0.36,0.02,0.02,1},kind=FX_STREAK});
}

effects_open :: () { fx_picture=find_picture("fx"); fx_shader=find_shader("puff"); }
effects_forget :: () { for *p:puffs p.*=.{}; for *m:fx_marks m.*=.{}; for *p:pieces p.*=.{}; for *f:flashes f.*=.{}; }
effects_draw :: () {
    fx_count=0; lights:=0;
    for *f:flashes { age:=time-f.born; if !f.born || age<0 || age>f.life || lights>=8 continue; draw_light(f.at,f.color*(1-age/f.life),f.reach); lights+=1; }
    for *m:fx_marks { age:=time-m.born; if !m.born || age>MARK_LIFE || length(m.at-camera.position)>ifx m.wide>1 then 400.0 else 70.0 continue; card_add(.{a=m.at,b=m.up,wide=m.wide*ifx m.wide>1 then 1.0 else 1.5,turn=m.turn,color=.{0.05,0.045,0.04,m.dark*clamp(MARK_LIFE-age,0,1)},soft=2},0.2); }
    tracers_draw(); lasting_draw(); gas_draw();
    for *p:puffs {
        if !p.born continue; age:=time-p.born; if age<0 || age>=p.life { if age>=p.life p.born=0; continue; }
        part:=age/p.life; moved:=ifx p.drag>0 then (1-exp(-p.drag*age))/p.drag else age; at:=p.at+p.speed*moved; at.y-=0.5*p.pull*age*age; wide:=p.small+(p.wide-p.small)*part;
        if p.kind==FX_STREAK { v:=p.speed*ifx p.drag>0 then exp(-p.drag*age) else 1.0; v.y-=p.pull*age; s:=max(length(v),0.01); long:=max(s*0.022,wide); c:=p.color; c.w*=1-part*part; card_streak(at-v*(long/s),at,wide,c,p.glow); continue; }
        frame:=clamp(cast(int)p.from+cast(int)(part*cast(float)(p.to-p.from+1)),0,63); card_square(p.kind,frame,at,wide*2,p.turn+p.spin*age,p.color,p.glow);
    }
    if !fx_count return;
    // Far ones first. Cards of about the same distance keep their order.
    for *n:fx_many n.*=0; for i:0..fx_count-1 fx_many[1024-fx_far[i]]+=1; for i:1..1024 fx_many[i]+=fx_many[i-1];
    for i:0..fx_count-1 { k:=1023-cast(int)fx_far[i]; card_puffs[fx_many[k]]=fx_cards[i]; fx_many[k]+=1; }
    upload("card_puffs",0,fx_count); draw_vertices("puff_corner",.{shader=fx_shader,count=6,things=cast(s32)fx_count,layer=.GLASS,no_shadow=true,color=fx_picture});
}
