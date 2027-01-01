// game/rollover.lua. A chassis off its wheels: airborne over a drop, bouncing
// or rolling. One rigid body with four sprung wheels and 24 hull
// contacts, each with its own floor height. Everything persistent lives in
// the replicated frame. +Z is forward and +X left. Positive pitch lifts the
// nose.
ROLL_STEPS :: 4;
ROLL_POINTS :: 28;
AIR_BITE :: 0.35; // how much of the angle of the front wheels counts at a touchdown
Roll_Point :: struct { p:[3]float64; wheel,belly:bool; spring,damper:float64; }
Roll_Contact :: struct { q:*Roll_Point; n:[3]float64; d:float64; }
Roll_Solve :: struct { r,n,a,t:[3]float64; mass,want,j:float64; }
roll_wrap :: (x:float64,to:float64)->float64 { return x+2*D_PI*floor_whole((to-x)/(2*D_PI)+0.5); }
floor_whole :: (x:float64)->float64 { n:=cast(float64)cast(int)x; if n>x n-=1; return n; }
// The same attitude can be written two ways, each plus whole turns. Pick the
// one nearest a reference so interpolation never takes the long way.
roll_near :: (angle:float64,pitch:float64,roll:float64,a:float64,p:float64,r:float64)->float64,float64,float64 {
    a1:=roll_wrap(angle,a); p1:=roll_wrap(pitch,p); r1:=roll_wrap(roll,r);
    a2:=roll_wrap(angle+D_PI,a); p2:=roll_wrap(D_PI-pitch,p); r2:=roll_wrap(roll+D_PI,r);
    if d_abs(a2-a)+d_abs(p2-p)+d_abs(r2-r)<d_abs(a1-a)+d_abs(p1-p)+d_abs(r1-r)-0.000001 return a2,p2,r2;
    return a1,p1,r1;
}
r_dot :: (a:[3]float64,b:[3]float64)->float64 { return a[0]*b[0]+a[1]*b[1]+a[2]*b[2]; }
r_cross :: (a:[3]float64,b:[3]float64)->[3]float64 { return .[a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0]]; }
r_add :: (a:[3]float64,b:[3]float64,s:float64)->[3]float64 { return .[a[0]+b[0]*s,a[1]+b[1]*s,a[2]+b[2]*s]; }

roll_points :: (c:*Car,points:*[ROLL_POINTS]Roll_Point)->int {
    n:=0;
    // Each spring carries the share of the weight resting on its axle.
    share:=(c.k.mass_z-c.k.rear)/(c.k.front-c.k.rear);
    for axle:0..1 {
        omega:=c.k.rear_rate; mass:=(1-share)*0.5; v:=c.k.rear;
        if !axle { omega=c.k.front_rate; mass=share*0.5; v=c.k.front; }
        for i:0..1 {
            u:=c.k.half; if i u= -u;
            points.*[n]=.{.[u,-16/(omega*omega)-c.k.mass_y,v-c.k.mass_z],true,false,omega*omega*mass,2*c.k.ratio*omega*mass*c.k.damper};
            n+=1;
        }
    }
    pair :: (points:*[ROLL_POINTS]Roll_Point,n:*int,c:*Car,u:float64,h:float64,v:float64,belly:bool=false) {
        for i:0..1 {
            w:=u; if i w= -w;
            points.*[n.*]=.{.[w,h-c.k.mass_y,v-c.k.mass_z],false,belly,0,0}; n.*+=1;
        }
    }
    side:float64=0.93; if c.kind==CAR_TRUCK side=0.95;
    pair(points,*n,c,c.k.width*0.6,c.k.belly,c.k.front,true); pair(points,*n,c,c.k.width*0.6,c.k.belly,c.k.rear,true);
    for i:0..1 {
        v:=0.62*c.k.length; if i v= -v;
        pair(points,*n,c,c.k.width*side,c.k.sill,v); pair(points,*n,c,c.k.width*0.95,c.k.belt,v);
    }
    for i:0..1 { v:=0.97*c.k.length; if i v= -v; pair(points,*n,c,c.k.width*0.8,c.k.belly+0.15,v); }
    pair(points,*n,c,c.k.width*0.78,c.k.hood,c.k.length*0.95); pair(points,*n,c,c.k.width*0.78,c.k.tail,-c.k.length*0.95);
    cab:float64=0.72; if c.kind==CAR_ATV cab=0.6;
    pair(points,*n,c,c.k.width*cab,c.k.roof-0.04,c.k.cabin0); pair(points,*n,c,c.k.width*cab,c.k.roof-0.04,c.k.cabin1);
    return n;
}
roll_floor :: (x:float64,y:float64,z:float64,reach:float64)->float64 {
    h:=car_height(x,z,y+reach-0.36);
    if h!=WALK_NONE && h>y-2.5 return h;
    // Under open ground the only way out is up.
    ground:=car_terrain(x,z);
    if ground!=WALK_NONE && ground<y+2.5 && (h==WALK_NONE || ground>h) return ground;
    return h;
}
roll_blocked :: (c:*Car,x:float64,y:float64,z:float64,angle:float64,grade:float64,bank:float64)->bool,bool,float64,float64 {
    if !car_in_bounds(x,z) return true,false,0,0;
    hit,nx,nz:=fleet_overlaps(c.id,c.kind,x,y,z,angle);
    if hit return true,true,nx,nz;
    solid,edge,sx,sz:=car_hull_blocked(c,x,y,z,angle,d_range(grade,-0.75,0.75),d_range(bank,-0.65,0.65),false);
    return solid,edge,sx,sz;
}
Roll_Body :: struct { l,u,f,v,w:[3]float64; ix,iy,iz:float64; }
// Response at arm r to a unit impulse along d, in unit mass terms.
roll_respond :: (b:*Roll_Body,r:[3]float64,d:[3]float64)->float64,[3]float64 {
    t:=r_cross(r,d);
    a:=r_add(r_add(r_add(.[0,0,0],b.l,r_dot(t,b.l)*b.ix),b.u,r_dot(t,b.u)*b.iy),b.f,r_dot(t,b.f)*b.iz);
    return 1+r_dot(t,a),a;
}
roll_push :: (b:*Roll_Body,j:float64,d:[3]float64,a:[3]float64) { b.v=r_add(b.v,d,j); b.w=r_add(b.w,a,j); }
roll_at :: (b:*Roll_Body,r:[3]float64)->[3]float64 { return r_add(r_cross(b.w,r),b.v,1); }
roll_arm :: (b:*Roll_Body,p:[3]float64)->[3]float64 { return r_add(r_add(r_add(.[0,0,0],b.l,p[0]),b.u,p[1]),b.f,p[2]); }
// Returns wheels on the ground, up.y and the hardest wall contact. pull is
// the engine's acceleration while the rear wheels touch.
roll_step :: (c:*Car,brake:bool,pull:float64)->int,float64,float64 {
    dt:float64=1.0/60;
    points:[ROLL_POINTS]Roll_Point=---; total:=roll_points(c,*points);
    b:Roll_Body;
    w:=2*c.k.width; h:=c.k.roof*0.8; l:=2*c.k.length;
    b.ix=12/(h*h+l*l); b.iy=12/(w*w+l*l); b.iz=12/(w*w+h*h);
    a0:=c.angle; p0:=c.pitch; r0:=c.roll;
    ca:=d_cos(a0); sa:=d_sin(a0); cp:=d_cos(p0); sp:=d_sin(p0); cr:=d_cos(r0); sr:=d_sin(r0);
    b.l=.[ca*cr-sa*sp*sr,cp*sr,-sa*cr-ca*sp*sr];
    b.u=.[-ca*sr-sa*sp*cr,cp*cr,sa*sr-ca*sp*cr];
    b.f=.[sa*cp,sp,ca*cp];
    pos:=r_add(r_add(.[c.x,c.y,c.z],b.u,c.k.mass_y),b.f,c.k.mass_z);
    ahead:=car_ahead(c);
    b.v=.[c.lateral*ca+ahead*sa,c.vy,ahead*ca-c.lateral*sa];
    wf:=c.roll_rate;
    // Only a car with road speed lands on softened side grip and a skimming
    // belly. A side that slaps down while rolling level takes no rebound.
    fast:=d_abs(ahead)>3;
    settle:float64=1.0; if fast settle=d_max(0,1-0.35*d_abs(wf));
    b.w=r_add(r_add(r_add(.[0,0,0],b.l,-c.pitch_rate),b.u,c.yaw_rate),b.f,wf);
    start:=pos;
    reach:=d_sqrt(r_dot(b.v,b.v))*dt*1.5+0.35;
    // One floor plane per possible contact for the whole tick.
    contacts:[ROLL_POINTS]Roll_Contact=---; count:=0;
    base:=roll_floor(pos[0],pos[1],pos[2],0.3); if base==WALK_NONE base= -1000000000.0;
    for i:0..total-1 {
        q:=*points[i]; p:=r_add(pos,roll_arm(*b,q.p),1);
        if !q.wheel && p[1]>base+1.2+reach continue;
        y:=roll_floor(p[0],p[1],p[2],reach);
        if y==WALK_NONE continue;
        base=d_max(base,y);
        if p[1]-y>reach continue;
        slope:[2]float64;
        for k:0..1 {
            dx:float64=0.3; dz:float64=0.0; if k { dx=0; dz=0.3; }
            up:=roll_floor(p[0]+dx,y+0.3,p[2]+dz,0.3); down:=roll_floor(p[0]-dx,y+0.3,p[2]-dz,0.3);
            // A step edge isn't a slope. Ignore samples that jump.
            if up==WALK_NONE || d_abs(up-y)>=0.45 up=y;
            if down==WALK_NONE || d_abs(down-y)>=0.45 down=y;
            slope[k]=(up-down)/0.6;
        }
        n:=1/d_sqrt(1+slope[0]*slope[0]+slope[1]*slope[1]);
        s:=*contacts[count]; count+=1;
        s.q=q; s.n=.[-slope[0]*n,n,-slope[1]*n];
        s.d=s.n[0]*p[0]+s.n[1]*y+s.n[2]*p[2];
    }
    step:=dt/ROLL_STEPS; grounded:=0; turned:=car_ride.steer && c.driver && c.steer!=0; ct:=d_cos(c.steer*AIR_BITE); st:=d_sin(c.steer*AIR_BITE);
    solve:[ROLL_POINTS]Roll_Solve=---;
    for 1..ROLL_STEPS {
        b.v[1]-=16*step;
        drag:=1-0.12*step; for *k:b.w k.*=k.**drag;
        grounded=0; hulls:=0; lift:[3]float64;
        for i:0..count-1 {
            s:=*contacts[i]; q:=s.q; n:=s.n;
            r:=roll_arm(*b,q.p);
            deep:=s.d-r_dot(n,r_add(pos,r,1));
            if deep<=0 continue;
            vel:=roll_at(*b,r); into:=r_dot(vel,n);
            mass,a:=roll_respond(*b,r,n);
            if q.wheel {
                facing:=r_dot(b.u,n);
                if facing<=0.35 || deep>=0.9 continue;
                grounded+=1;
                // Springs push but never pull. A damper may stop the hub this
                // substep, never reverse it.
                // The wheels of a car with road speed give nothing back.
                damper:=q.damper; if fast && car_ride.jump>0 { damper*=car_ride.wheel/(c.k.ratio*c.k.damper); if into>0 damper*=2; }
                force:=d_max(0,q.spring*deep-damper*into)*facing;
                j:=d_min(force*step,d_max(q.spring*deep*step,-into/mass+q.spring*deep*step));
                roll_push(*b,j,n,a);
                // Tyre forces act close to the height of the mass centre, so
                // a leaning car slides level.
                ahead_of:=b.f; if turned && q.p[2]>0 ahead_of=r_add(r_add(.[0,0,0],b.f,ct),b.l,st);
                across:=r_cross(n,ahead_of); hub:=r;
                if fast hub=r_add(r,b.u,-0.85*q.p[1]);
                side:=r_dot(vel,across); grip:=1.1*j;
                m,e:=roll_respond(*b,hub,across);
                hold:=grip; if fast && q.p[2]>0 hold=0.3*grip;
                roll_push(*b,d_range(-side/m*0.5,-hold,hold),across,e);
                along:=r_dot(vel,ahead_of);
                hold=0.2*j; if fast hold=0.03*j; if brake hold=grip;
                m,e=roll_respond(*b,hub,ahead_of);
                if pull!=0 && q.p[2]<0 roll_push(*b,d_range(pull*0.5*step,-grip,grip),b.f,e);
                roll_push(*b,d_range(-along/m*0.25,-hold,hold),ahead_of,e);
            } else {
                // Collect hull contacts first so no corner takes the whole hit.
                t:=*solve[hulls]; hulls+=1;
                t.r=r; t.n=n; t.mass=mass; t.a=a; t.j=0; t.t=.[0,0,0]; t.want=0;
                if into< -1.5 { k:float64=0.05; if q.belly k=c.k.kick*settle*car_ride.kick; t.want=d_min(3.2,-into*k); }
                need:=d_max(0,deep-0.01)*0.35; have:=r_dot(lift,n);
                if need>have lift=r_add(lift,n,need-have);
            }
        }
        // Sweep the contacts both ways so left and right stay even.
        if hulls for pass:1..6 for index:0..hulls-1 {
            i:=index; if pass%2==0 i=hulls-1-index;
            s:=*solve[i]; n:=s.n;
            vel:=roll_at(*b,s.r); into:=r_dot(vel,n);
            all:=d_max(0,s.j+(s.want-into)/s.mass*0.8);
            roll_push(*b,all-s.j,n,s.a); s.j=all;
            vel=roll_at(*b,s.r); into=r_dot(vel,n);
            t:=r_add(vel,n,-into); slide:=d_sqrt(r_dot(t,t));
            if slide<=0.00001 continue;
            // Friction is a vector capped by the pressure on this corner.
            for *k:t k.*/=slide;
            m:=roll_respond(*b,s.r,t);
            g:=r_add(s.t,t,-slide/m); size:=d_sqrt(r_dot(g,g));
            cap:=0.8*all; if fast && b.u[1]>0.6 cap=0.1*all;
            if size>cap for *k:g k.*=k.**(cap/size);
            j:=r_add(g,s.t,-1); s.t=g;
            size=d_sqrt(r_dot(j,j));
            if size<=0.000000001 continue;
            for *k:j k.*/=size;
            skip2,e:=roll_respond(*b,s.r,j);
            roll_push(*b,size,j,e);
        }
        pos=r_add(r_add(pos,b.v,step),lift,1);
        // Turn the frame, then square it up again.
        b.f=r_add(b.f,r_cross(b.w,b.f),step); b.u=r_add(b.u,r_cross(b.w,b.u),step);
        n:=1/d_sqrt(r_dot(b.f,b.f)); for *k:b.f k.*=k.**n;
        b.u=r_add(b.u,b.f,-r_dot(b.u,b.f));
        n=1/d_sqrt(r_dot(b.u,b.u)); for *k:b.u k.*=k.**n;
        b.l=r_cross(b.u,b.f);
    }
    // Walls, trunks and other vehicles act on the horizontal motion.
    lowest:float64=1000000000.0;
    for i:4..total-1 lowest=d_min(lowest,roll_arm(*b,points[i].p)[1]);
    crash:float64;
    mid:=c.k.roof*0.5-c.k.mass_y; level:=d_max(base,pos[1]+lowest);
    ox:=b.u[0]*mid-b.f[0]*c.k.mass_z; oz:=b.u[2]*mid-b.f[2]*c.k.mass_z;
    heading:=atan2_fn(b.f[0],b.f[2]); grade,bank:float64;
    if b.u[1]>0.8 { grade=b.f[1]/b.u[1]; bank=b.l[1]/b.u[1]; }
    stop,edge,nx,nz:=roll_blocked(c,pos[0]+ox,level,pos[2]+oz,heading,grade,bank);
    if stop {
        if edge {
            into:=b.v[0]*nx+b.v[2]*nz;
            if into<0 { crash= -into; b.v[0]-=1.15*into*nx; b.v[2]-=1.15*into*nz; }
            moved:=(pos[0]-start[0])*nx+(pos[2]-start[2])*nz;
            if moved<0 { pos[0]-=moved*nx; pos[2]-=moved*nz; }
            // Work out of anything the hull already overlaps.
            if roll_blocked(c,start[0]+ox,level,start[2]+oz,heading,grade,bank) { pos[0]+=nx*0.03; pos[2]+=nz*0.03; }
        } else { pos[0]=start[0]; pos[2]=start[2]; b.v[0]*=0.5; b.v[2]*=0.5; }
    }
    flat:=d_sqrt(b.f[0]*b.f[0]+b.f[2]*b.f[2]);
    c.angle,c.pitch,c.roll=roll_near(heading,atan2_fn(b.f[1],flat),atan2_fn(b.l[1],b.u[1]),a0,p0,r0);
    at:=r_add(r_add(pos,b.u,-c.k.mass_y),b.f,-c.k.mass_z);
    c.x=at[0]; c.y=at[1]; c.z=at[2];
    c.pitch_rate= -r_dot(b.w,b.l); c.yaw_rate=r_dot(b.w,b.u); c.roll_rate=r_dot(b.w,b.f);
    side,forward:=car_into(c.angle,b.v[0],b.v[2]);
    c.vy=b.v[1]; c.lateral=side;
    c.speed=d_sqrt(b.v[0]*b.v[0]+b.v[2]*b.v[2]); if forward<0 c.speed= -c.speed;
    return grounded,b.u[1],crash;
}
