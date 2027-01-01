//
// What stops somebody on foot. The server, the prediction and the bots all ask the same.
//
WALK_STEP :: 0.38;
Walk_Patch :: struct {             // the doors, panes and barrels around one body. Walls are found by walk_run
    ready:bool;
    x,z,feet:float;                // where they were looked up
    panel_count,volume_count:int;
    panels:[1024]u16;
    volumes:[256]u16;
}
// Selected by the caller before moving a player. Null is an open flat plane at the current ground height.
walk_world:*Walk_Patch;
WALK_NEAR :: 24.0;                 // so far around they are looked up
WALK_KEEP :: 6.0;                  // and so far one may go before it is done again

walk_holds :: (w:*Walk_Patch,x:float,z:float,feet:float)->bool {
    return w.ready && walk_abs(x-w.x)<WALK_KEEP && walk_abs(z-w.z)<WALK_KEEP && walk_abs(feet-w.feet)<WALK_KEEP;
}
walk_covers :: (w:*Walk_Patch,x:float,z:float,feet:float)->bool { return walk_holds(w,x,z,feet); }
walk_visit :: (w:*Walk_Patch,x:float,z:float,feet:float) {
    walk_world=w; if walk_holds(w,x,z,feet) return;
    w.ready=true; w.x=x; w.z=z; w.feet=feet; w.panel_count=0; w.volume_count=0;
    for tz:grid(z+246-WALK_NEAR,64)..grid(z+246+WALK_NEAR,64) for tx:grid(x-112-WALK_NEAR,64)..grid(x-112+WALK_NEAR,64) {
        if tx< -128 || tx>127 || tz< -128 || tz>127 continue;
        tile:=(tz+128)*256+tx+128;
        for i:cast(int)solid_volume_first[tile]..cast(int)solid_volume_first[tile+1]-1 {
            v:=*solid_volumes[i]; if walk_abs(v.x-x)>WALK_NEAR || walk_abs(v.z-z)>WALK_NEAR || v.high<feet-24 || v.low>feet+24 continue;
            if w.volume_count>=w.volumes.count { walk_full("The list of barrels around somebody"); break; }
            w.volumes[w.volume_count]=cast(u16)i; w.volume_count+=1;
        }
        for i:cast(int)solid_panel_first[tile]..cast(int)solid_panel_first[tile+1]-1 {
            p:=*solid_panels[i]; if walk_abs(p.base[0]-x)>WALK_NEAR || walk_abs(p.base[2]-z)>WALK_NEAR || p.base[1]<feet-28 || p.base[1]>feet+24 continue;
            if w.panel_count>=w.panels.count { walk_full("The list of doors around somebody"); break; }
            w.panels[w.panel_count]=cast(u16)i; w.panel_count+=1;
        }
    }
}
walk_solid :: (f:*Walk_Face)->bool { return !f.owner || !net_breaks[f.owner-1]; }
// Front faces only, as in staticworld.vertical. Returns the first contact
// from y0 toward y1 and its unit normal's Y.
WALK_NONE :: -1000000.0;
walk_ray :: (x:float64,y0:float64,z:float64,y1:float64,only:u32=0)->float64,float64 {
    w:=walk_world; dy:=y1-y0;
    hit:float64=WALK_NONE; limit:float64=1; normal:float64;
    for index:walk_run(w,x,z) {
        f:=*land_faces[index];
        if only && !(f.flags&only) continue;
        if dy<0 { if f.low>y0 || f.high<y1 continue; }
        else if f.high<y0 || f.low>y1 continue;
        ax:=cast(float64)f.a[0]; az:=cast(float64)f.a[2];
        bx:=f.b[0]-ax; bz:=f.b[2]-az; cx:=f.c[0]-ax; cz:=f.c[2]-az;
        px:=dy*cz; pz:= -dy*cx;
        det:=bx*px+bz*pz;
        if det<=0.000000000001 continue;
        sx:=x-ax; sz:=z-az;
        s:=sx*px+sz*pz; if s<0 continue;
        qy:=sz*bx-sx*bz; t:=dy*qy;
        if t<0 || s+t>det || !walk_solid(f) continue;
        ay:=cast(float64)f.a[1];
        sy:=y0-ay; by:=f.b[1]-ay; cy:=f.c[1]-ay;
        k:=(cx*(sy*bz-sz*by)+cy*qy+cz*(sx*by-sy*bx))/det;
        if k<0 || k>=limit continue;
        limit=k; hit=y0+dy*k;
        nx:=by*cz-bz*cy; ny:=bz*cx-bx*cz; nz:=bx*cy-by*cx;
        normal=ny/sqrt_fn(nx*nx+ny*ny+nz*nz);
    }
    return hit,normal;
}
walk_terrain :: (x:float64,z:float64)->float64 {
    y:=walk_ray(x,1100,z,-1050,FACE_TERRAIN);
    return y;
}
walk_roof :: (x:float64,z:float64,top:float64,base:float64)->float64,bool {
    w:=walk_world; best:=base; opened:bool;
    for i:0..w.panel_count-1 {
        p:=*solid_panels[w.panels[i]];
        if !p.roof continue;
        dx:=x-p.base[0]; dz:=z-p.base[2];
        dy:= -(p.n[0]*dx+p.n[2]*dz)/p.n[1];
        y:=p.base[1]+dy;
        if y>top || y<=best continue;
        a:=dx*p.u[0]+dy*p.u[1]+dz*p.u[2]; b:=dx*p.v[0]+dy*p.v[1]+dz*p.v[2];
        if a<0 || a>p.width || b<0 || b>p.height continue;
        if net_breaks[p.key] opened=true; else best=y;
    }
    return best,opened;
}
// game/town.lua indoors. Something solid within seven metres of the head.
walk_indoors :: (p:*Walker)->bool {
    if !walk_world return false;
    y:=cast(float64)(p.ground+p.y)+1.4-0.48*p.crouch-p.flat;
    up:=walk_ray(p.x,y,p.z,y+7); if up!=WALK_NONE return true;
    down:=walk_ray(p.x,y+7,p.z,y); if down!=WALK_NONE return true;
    roof:=walk_roof(p.x,p.z,y+7,y);
    return roof>y;
}
walk_mesh_height :: (x:float64,z:float64,level:float64)->float64 {
    h:=walk_ray(x,level+0.36,z,level-18);
    // Retry shared edges where neighbouring tiles can round differently.
    if h==WALK_NONE { a:=walk_ray(x+0.003,level+0.36,z+0.004,level-18); h=a; }
    if h==WALK_NONE { a:=walk_ray(x-0.003,level+0.36,z-0.004,level-18); h=a; }
    r:=walk_roof(x,z,level+0.36,h);
    return r;
}
// town.height. Landing floor within reach below, or the supplied fallback.
walk_height :: (x:float64,z:float64,level:float64,fallback:float64)->float64 {
    if !walk_world return fallback;
    h:=walk_mesh_height(x,z,level);
    if h!=WALK_NONE && h>level-18 return h;
    return fallback;
}

// Clip a triangle to the player's vertical extent, then measure the
// horizontal distance from the capsule axis to the remaining outline.
Walk_Clip :: struct { count:int; p:[8][3]float64; }
walk_clip :: (src:*Walk_Clip,out:*Walk_Clip,y:float64,sign:float64) {
    out.count=0;
    if !src.count return;
    a:=src.p[src.count-1];
    for j:0..src.count-1 {
        b:=src.p[j];
        inside:=(b[1]-y)*sign>=0;
        if inside!=((a[1]-y)*sign>=0) {
            t:=(y-a[1])/(b[1]-a[1]);
            out.p[out.count]=.[a[0]+(b[0]-a[0])*t,y,a[2]+(b[2]-a[2])*t]; out.count+=1;
        }
        if inside { out.p[out.count]=b; out.count+=1; }
        a=b;
    }
}
walk_distance2 :: (c:*Walk_Clip,x:float64,z:float64)->float64,float64,float64 {
    nearest:=100000000000.0; ex,ez:float64;
    if !c.count return nearest,ex,ez;
    a:=c.p[c.count-1][0]; b:=c.p[c.count-1][2];
    for j:0..c.count-1 {
        u:=c.p[j][0]; v:=c.p[j][2];
        dx:=u-a; dz:=v-b; span:=dx*dx+dz*dz; t:float64;
        if span>0 { t=((x-a)*dx+(z-b)*dz)/span; if t<0 t=0; if t>1 t=1; }
        px:=x-a-t*dx; pz:=z-b-t*dz; d:=px*px+pz*pz;
        if d<nearest { nearest=d; ex=a+t*dx; ez=b+t*dz; }
        a=u; b=v;
    }
    return nearest,ex,ez;
}
walk_outside :: (f:*Walk_Face,x:float64,z:float64,r:float64)->bool {
    if f.a[0]>x+r && f.b[0]>x+r && f.c[0]>x+r return true;
    if f.a[0]<x-r && f.b[0]<x-r && f.c[0]<x-r return true;
    if f.a[2]>z+r && f.b[2]>z+r && f.c[2]>z+r return true;
    if f.a[2]<z-r && f.b[2]<z-r && f.c[2]<z-r return true;
    return false;
}
walk_band :: (f:*Walk_Face,low:float64,high:float64,out:*Walk_Clip) {
    source:Walk_Clip=---; mid:Walk_Clip=---;
    source.count=3;
    for k:0..2 { source.p[0][k]=f.a[k]; source.p[1][k]=f.b[k]; source.p[2][k]=f.c[k]; }
    walk_clip(*source,*mid,low,1); walk_clip(*mid,out,high,-1);
}
walk_wall :: (x:float64,z:float64,tx:float64,tz:float64,low:float64,high:float64)->bool,float64,float64 {
    w:=walk_world; r:float64=WALK_RADIUS;
    for index:walk_run(w,tx,tz) {
        f:=*land_faces[index];
        if (f.flags&(FACE_WALL|FACE_SHELL))!=FACE_WALL || f.high<=low || f.low>=high || walk_outside(f,tx,tz,r) || !walk_solid(f) continue;
        band:Walk_Clip=---;
        walk_band(f,low,high,*band);
        d:=walk_distance2(*band,tx,tz);
        if d>=r*r continue;
        // Touching players may slide along a face or back away from it.
        before,ex,ez:=walk_distance2(*band,x,z);
        if d+0.000000001<before || (x-ex)*(tx-x)+(z-ez)*(tz-z)< -0.000000001 return true,ex,ez;
    }
    return false,0,0;
}
walk_crown :: (x:float64,z:float64,low:float64,high:float64)->bool,float64 {
    w:=walk_world; r:float64=WALK_RADIUS; found:bool; limit:float64;
    for index:walk_run(w,x,z) {
        f:=*land_faces[index];
        // This query alone includes wreck meshes, but never boulders.
        if !(f.flags&FACE_WALL) || ((f.flags&FACE_SHELL)!=0 && !f.owner) || f.high<=low || f.low>=high || walk_outside(f,x,z,r) || !walk_solid(f) continue;
        band:Walk_Clip=---;
        walk_band(f,low,high,*band);
        d:=walk_distance2(*band,x,z);
        if d>=r*r continue;
        h:float64=f.low; if h<low h=low;
        if !found || h<limit limit=h;
        found=true;
    }
    return found,limit;
}
// Closest point on an upward face in plan view.
walk_support_height :: (f:*Walk_Face,x:float64,z:float64,low:float64,high:float64)->bool,float64,float64,float64 {
    if f.high<=low || f.low>high return false,0,0,0;
    ax:=cast(float64)f.a[0]; ay:=cast(float64)f.a[1]; az:=cast(float64)f.a[2];
    u:=x-ax; v:=z-az;
    bx:=f.b[0]-ax; bz:=f.b[2]-az; cx:=f.c[0]-ax; cz:=f.c[2]-az;
    det:=bz*cx-bx*cz; s:=v*cx-u*cz; t:=bz*u-bx*v;
    if s>=0 && t>=0 && s+t<=det {
        h:=ay+(s*(f.b[1]-ay)+t*(f.c[1]-ay))/det;
        return h>low && h<=high,h,x,z;
    }
    best:float64=WALK_RADIUS*WALK_RADIUS; found:bool; height,px,pz:float64;
    p:=V3.[f.a,f.b,f.c];
    for i:0..2 {
        a:=p[i]; b:=p[(i+1)%3];
        dx:=cast(float64)b[0]-a[0]; dz:=cast(float64)b[2]-a[2];
        g:=x-a[0]; h:=z-a[2]; span:=dx*dx+dz*dz; k:float64;
        if span>0 { k=(g*dx+h*dz)/span; if k<0 k=0; if k>1 k=1; }
        d:=(g-k*dx)*(g-k*dx)+(h-k*dz)*(h-k*dz);
        if d<best {
            best=d; found=true; height=a[1]+k*(cast(float64)b[1]-a[1]);
            px=a[0]+k*dx; pz=a[2]+k*dz;
        }
    }
    return found && height>low && height<=high,height,px,pz;
}
walk_support :: (x:float64,z:float64,ground_y:float64,feet:float64)->float64 {
    if ground_y>=feet-0.04 return ground_y;
    best:=ground_y;
    for index:walk_run(walk_world,x,z) {
        f:=*land_faces[index];
        if (f.flags&(FACE_TOP|FACE_SHELL))!=FACE_TOP || walk_outside(f,x,z,WALK_RADIUS) || !walk_solid(f) continue;
        ok,h:=walk_support_height(f,x,z,best,feet+0.001);
        if ok best=h;
    }
    return best;
}
// Returns 0 without a tread, 1 with a higher tread and 2 for a blocked edge.
walk_tread :: (x:float64,z:float64,tx:float64,tz:float64,ground_y:float64,step_top:float64,head:float64)->int,float64,float64,float64 {
    best:=ground_y; found:=0;
    for index:walk_run(walk_world,tx,tz) {
        f:=*land_faces[index];
        if (f.flags&(FACE_TOP|FACE_SHELL|FACE_TERRAIN))!=FACE_TOP || walk_outside(f,tx,tz,WALK_RADIUS) || !walk_solid(f) continue;
        ok,h,u,v:=walk_support_height(f,tx,tz,best,head);
        if !ok continue;
        if h>step_top {
            // A cap may have no skirt. Block its leading edge only.
            if (tx-u)*(tx-x)+(tz-v)*(tz-z)< -0.000000001 return 2,0,u,v;
        } else { best=h; found=1; }
    }
    return found,best,0,0;
}
walk_panel_distance2 :: (p:*Solid_Panel,u:V3,v:V3,x:float64,y:float64,z:float64,height:float64)->float64 {
    a:Walk_Clip=---; b:Walk_Clip=---;
    a.count=4;
    for k:0..2 {
        a.p[0][k]=p.base[k]; a.p[1][k]=p.base[k]+u[k]*p.width;
        a.p[2][k]=a.p[1][k]+v[k]*p.height; a.p[3][k]=p.base[k]+v[k]*p.height;
    }
    walk_clip(*a,*b,y,1); walk_clip(*b,*a,y+height,-1);
    d:=walk_distance2(*a,x,z);
    return d;
}
// A leaf can swing onto someone who stands in its way. It never stops a step
// that does not go deeper, and once it has swung more than a centimeter into
// the body it does not stop any, or the wall behind would hold them there.
walk_leaf_yields :: (index:int,before:float64,after:float64)->bool {
    if solid_panels[index].kind!=PANEL_DOOR || before>=WALK_RADIUS*WALK_RADIUS return false;
    if after+0.000000001>=before return true;
    slot:=net_door_slot[index];
    return slot!=0 && net_doors[slot-1].fraction>0 && before<(WALK_RADIUS-0.01)*(WALK_RADIUS-0.01);
}
Walk_Block :: struct { solid,edge,lid:bool; ex,ez,support:float64; }
// A step passes where it starts. Without one, any contact blocks.
walk_ghosts:bool; // a bot looks for a way through doors that it can open
walk_blocked :: (x:float64,y:float64,z:float64,top:float64,moving:bool=false,x0:float64=0,z0:float64=0)->Walk_Block {
    r:Walk_Block; w:=walk_world;
    for i:0..w.volume_count-1 {
        b:=*solid_volumes[w.volumes[i]];
        if net_breaks[b.key] || cover_table.kind[b.key]==2 || y+top<=b.low+0.02 || !(b.lid || y<b.high-0.04) continue;
        dx:=x-b.x; dz:=z-b.z; t:float64;
        if b.span>=0.0001 { t=(dx*b.dx+dz*b.dz)/b.span; if t<0 t=0; if t>1 t=1; }
        px:=dx-t*b.dx; pz:=dz-t*b.dz;
        if px*px+pz*pz>=b.r2 continue;
        if y<b.high-0.04 { r.solid=true; return r; }
        // Stay on the lid until the entire body clears its rim.
        if !r.lid || b.high>r.support r.support=b.high;
        r.lid=true;
    }
    for i:0..w.panel_count-1 {
        index:=cast(int)w.panels[i]; p:=*solid_panels[index];
        if p.roof || (p.kind==PANEL_PANE && net_breaks[p.key]) || (walk_ghosts && p.kind==PANEL_DOOR) continue;
        dx:=x-p.base[0]; dz:=z-p.base[2];
        if dx>8 || dx< -8 || dz>8 || dz< -8 continue;
        u,v:=panel_axes(index);
        if p.tilted {
            d:=walk_panel_distance2(p,u,v,x,y,z,top);
            if d>=WALK_RADIUS*WALK_RADIUS || (moving && walk_leaf_yields(index,walk_panel_distance2(p,u,v,x0,y,z0,top),d)) continue;
            r.solid=true; return r;
        }
        if y+top<p.base[1] || y>p.base[1]+p.height continue;
        along:=dx*u[0]+dz*u[2];
        if along<0 along=0; if along>p.width along=p.width;
        px:=dx-along*u[0]; pz:=dz-along*u[2];
        if px*px+pz*pz>=WALK_RADIUS*WALK_RADIUS continue;
        if moving && p.kind==PANEL_DOOR {
            ax:=x0-p.base[0]; az:=z0-p.base[2]; at:=ax*u[0]+az*u[2];
            if at<0 at=0; if at>p.width at=p.width;
            ax-=at*u[0]; az-=at*u[2];
            if walk_leaf_yields(index,ax*ax+az*az,px*px+pz*pz) continue;
        }
        r.solid=true;
        if p.kind==PANEL_PANE && (along==0 || along==p.width) {
            r.edge=true; r.ex=p.base[0]+along*u[0]; r.ez=p.base[2]+along*u[2];
        }
        return r;
    }
    return r;
}
// A jump through a broken pane folds the body to 1.16 m at the sill.
WALK_TUCK :: 1.16;
walk_window :: (x:float64,z:float64,feet:float64,top:float64,rising:bool=false)->float64,bool {
    if top<=WALK_TUCK return top,false;
    reach:float64=0.10; if rising reach=0.35;
    w:=walk_world;
    for i:0..w.panel_count-1 {
        p:=*solid_panels[w.panels[i]];
        if p.kind!=PANEL_PANE || p.roof || !net_breaks[p.key] || feet<p.base[1]-reach || feet>p.base[1]+0.42 continue;
        dx:=x-p.base[0]; dz:=z-p.base[2];
        along:=dx*p.u[0]+dz*p.u[2]; gap:=dx*p.u[2]-dz*p.u[0];
        if along>0 && along<p.width && gap<0.65 && gap> -0.65 return WALK_TUCK,true;
    }
    return top,false;
}
// town.windowDrop. The picture and the eyes start folding before the frame, and
// a crooked jump leans between its posts.
Walk_Fold :: struct { drop,fold,x,z,yaw:float; }
walk_ease :: (v:float64)->float64 { t:=v; if t<0 t=0; if t>1 t=1; return t*t*(3-2*t); }
walk_fold :: (p:*Walker)->Walk_Fold {
    r:Walk_Fold; w:=walk_world; if !net_break_count || !w || p.prone return r;
    lo :: (a:float64,b:float64)->float64 { if a<b return a; return b; }
    hi :: (a:float64,b:float64)->float64 { if a>b return a; return b; }
    size :: (a:float64)->float64 { if a<0 return -a; return a; }
    feet:=cast(float64)p.ground+p.y; best:float64; sn:=sin_fn(p.yaw); cs:=cos_fn(p.yaw); jump:=cast(float64)p.jump_tick;
    for i:0..w.panel_count-1 {
        q:=*solid_panels[w.panels[i]]; if q.kind!=PANEL_PANE || q.roof || !net_breaks[q.key] || q.height<WALK_TUCK continue;
        rise:=feet-q.base[1]; if rise< -1.10 || rise>0.85 continue;
        dx:=p.x-q.base[0]; dz:=p.z-q.base[2]; ux:=cast(float64)q.u[0]; uz:=cast(float64)q.u[2];
        along:=dx*ux+dz*uz-q.width*0.5; edge:=size(along)-q.width*0.5; gap:=size(dx*uz-dz*ux); if edge>0.26 || gap>1.6 continue;
        speed:=size(p.forward*(sn*uz-cs*ux)-p.side*(cs*uz+sn*ux)); blend:=0.22+lo(0.9,speed*0.18);
        f:=walk_ease((0.26-edge)/0.26)*walk_ease((0.85-rise)/0.4); tuck:=1.94+rise-q.height;
        if rise>= -0.75 r.drop=cast(float)hi(r.drop,f*walk_ease(1+(0.48-gap)/blend)*lo(0.70,tuck));
        if jump==0 && tuck<=0 continue;
        start:=walk_ease(jump/6)*walk_ease((rise+1.10)/0.11); close:=walk_ease(1+(0.61-gap)/lo(0.99,blend+0.18));
        r.fold=cast(float)hi(r.fold,f*close*hi(start,walk_ease((2.32+rise-q.height)/0.35)));
        if jump==0 || edge>=0 || gap>=0.78 || tuck<=0 continue;
        tangent:= -sn*ux-cs*uz; normal:= -sn*uz+cs*ux;
        weight:=f*walk_ease((0.78-gap)/0.4)*walk_ease(-edge/0.13)*walk_ease((size(normal)-0.6)/0.3)*walk_ease(tuck/0.33);
        if weight<=best continue;
        free:=hi(0,q.width*0.5-0.335); center:=along+0.155*tangent; shift:=weight*hi(-0.165,lo(0.165,hi(-free,lo(free,center))-center));
        r.x=cast(float)(shift*ux); r.z=cast(float)(shift*uz); r.yaw=cast(float)(weight*hi(-0.18,lo(0.18,0.48*tangent/normal))); best=weight;
    }
    return r;
}
walk_sill :: (x:float64,z:float64,feet:float64,floor_y:float64)->float64 {
    h:=floor_y; w:=walk_world;
    if h>=feet return h;
    for i:0..w.panel_count-1 {
        p:=*solid_panels[w.panels[i]];
        if p.kind!=PANEL_PANE || p.roof || !net_breaks[p.key] || p.height<WALK_TUCK continue;
        rise:=feet-p.base[1];
        if rise< -0.10 || rise>0.42 || h>=p.base[1]+0.06 continue;
        dx:=x-p.base[0]; dz:=z-p.base[2];
        along:=dx*p.u[0]+dz*p.u[2]; gap:=dx*p.u[2]-dz*p.u[0];
        if along<=0 || along>=p.width || gap>=WALK_RADIUS || gap<= -WALK_RADIUS continue;
        y,ny:=walk_ray(x-gap*p.u[2],p.base[1]+0.06,z+gap*p.u[0],p.base[1]-0.10);
        if y!=WALK_NONE && ny>0.62 && y<=feet+0.001 && y>h h=y;
    }
    return h;
}
Walk_Step :: struct { ok,edge:bool; floor_y,ex,ez:float64; }
walk_step :: (x:float64,z:float64,dx:float64,dz:float64,feet:float64,height:float64,slide:bool,airborne:bool)->Walk_Step {
    r:Walk_Step;
    a:=x+dx; b:=z+dz;
    if d_abs(a-LAND_X)>LAND_FAR || d_abs(b-LAND_Z)>LAND_FAR return r;
    f:=walk_mesh_height(a,b,feet);
    land:=walk_terrain(a,b);
    if land!=WALK_NONE && (f==WALK_NONE || land>f+0.001) f=land;
    if f==WALK_NONE || f>feet+WALK_STEP return r;
    car:=walk_car_top(a,b);
    if car!=WALK_NONE {
        if car>feet+0.35 return r;
        if car>f f=car;
    }
    lid:=supply_lid(a,b,WALK_RADIUS);
    if lid!=WALK_NONE {
        if lid>feet+0.35 return r;
        if lid>f f=lid;
    }
    top,tucked:=walk_window(a,b,feet,height);
    block:=walk_blocked(a,feet,b,top,true,x,z);
    if block.solid {
        if tucked || slide { r.edge=block.edge; r.ex=block.ex; r.ez=block.ez; }
        return r;
    }
    if block.lid && block.support>f f=block.support;
    if !tucked {
        // Do not lift a rising jumper onto a tread before the feet clear it.
        state,tread,px,pz:=walk_tread(x,z,a,b,f,feet+WALK_STEP,feet+top);
        if state==2 { if slide { r.edge=true; r.ex=px; r.ez=pz; } return r; }
        if state==1 && (!airborne || tread<=feet) f=tread;
    }
    low:=feet+0.351; if f+0.001>low low=f+0.001;
    head:=feet; if !airborne && f>feet head=f;
    head+=top;
    wall,u,v:=walk_wall(x,z,a,b,low,head);
    if wall { if slide || tucked { r.edge=true; r.ex=u; r.ez=v; } return r; }
    overhead:=walk_ray(a,low,b,head);
    if overhead!=WALK_NONE return r;
    pane:=walk_roof(a,b,head,low);
    if pane>low return r;
    r.ok=true; r.floor_y=f;
    return r;
}
walk_slide :: (x:float64,z:float64,dx:float64,dz:float64,feet:float64,top:float64,ex:float64,ez:float64,airborne:bool)->bool,float64,float64,float64 {
    nx:=x-ex; nz:=z-ez; d2:=nx*nx+nz*nz; dot:=dx*nx+dz*nz;
    if dot>=0 || d2<WALK_RADIUS*WALK_RADIUS return false,0,0,0;
    sx:=dx-dot*nx/d2; sz:=dz-dot*nz/d2;
    s:=walk_step(x,z,sx,sz,feet,top,false,airborne);
    return s.ok,s.floor_y,sx,sz;
}
// Something broke within reach of these feet. The longest sections measure 8 m.
WALK_BROKEN :: 12.0;
walk_broken :: (x:float64,z:float64,feet:float64)->bool {
    for i:0..cast(int)net_break_count-1 {
        e:=*net_break_events[i]; dx:=x-e.x; dz:=z-e.z; dy:=feet-e.y;
        if dx*dx+dz*dz<WALK_BROKEN*WALK_BROKEN && dy*dy<WALK_BROKEN*WALK_BROKEN return true;
    }
    return false;
}
// A jump that travels backward clears a slightly higher edge.
WALK_BACK_LIFT :: 0.15;
walk_lift:float64;
// town.move. Substeps stay below a quarter of the body radius.
walk_move :: (x0:float64,z0:float64,mx:float64,mz:float64,floor_y:float64,air:float64,crouch:float64)->float64,float64,float64 {
    x:=x0; z:=z0; h:=floor_y;
    if !walk_world return x+mx,z+mz,h;
    longest:=mx; if longest<0 longest= -longest;
    other:=mz; if other<0 other= -other;
    if other>longest longest=other;
    n:=cast(int)(longest/0.065); if cast(float64)n*0.065<longest n+=1; if n<1 n=1;
    dx:=mx/cast(float64)n; dz:=mz/cast(float64)n;
    top:=1.74-crouch*0.48-walk_lift; feet:=h+air+walk_lift;
    go_x:=dx>0.0000001 || dx< -0.0000001; go_z:=dz>0.0000001 || dz< -0.0000001;
    if !go_x && !go_z {
        if air==0 {
            skip5,opened:=walk_roof(x,z,h+0.01,h-0.01);
            if opened h=walk_height(x,z,h,h);
            // Whoever stood on a prop that broke falls at once, not with the next step.
            else if walk_broken(x,z,h) { s:=walk_step(x,z,0,0,feet,top,false,false); if s.ok && s.floor_y<h-0.01 h=s.floor_y; }
        } else {
            lid:=supply_lid(x,z,WALK_RADIUS); if lid!=WALK_NONE && lid<=feet+0.35 && lid>h h=lid;
        }
        near:=supply_shifted(x,z,h);
        for i:0..fleet_count-1 { v:=*net_vehicles[fleet_ids[i]]; cx:=x-v.x; cz:=z-v.z; if cx*cx+cz*cz<25 { near=true; break; } }
        if near { s:=walk_step(x,z,0,0,feet,top,false,false); if s.ok h=s.floor_y; }
    }
    for 1..n {
        ox:=x; oz:=z;
        slide:=air==0 && go_x && go_z;
        first,second:Walk_Step;
        if go_x {
            first=walk_step(x,z,dx,0,feet,top,slide,air>0);
            if first.ok { x+=dx; h=first.floor_y; if h>feet feet=h; }
        }
        if go_z {
            second=walk_step(x,z,0,dz,feet,top,slide,air>0);
            if second.ok { z+=dz; h=second.floor_y; if h>feet feet=h; }
        }
        // Both axes can point into a corner. Keep the tangent if the whole
        // footprint clears, trying the X contact after the Z contact.
        if x!=ox || z!=oz continue;
        last:=second; if !(go_z && !second.ok && second.edge) last=first;
        if !last.edge || last.ok continue;
        ok,f,sx,sz:=walk_slide(x,z,dx,dz,feet,top,last.ex,last.ez,air>0);
        if !ok && !slide && second.edge && first.edge && (first.ex!=last.ex || first.ez!=last.ez) {
            ok,f,sx,sz=walk_slide(x,z,dx,dz,feet,top,first.ex,first.ez,air>0);
        }
        if ok { x+=sx; z+=sz; h=f; if h>feet feet=h; }
    }
    h=walk_support(x,z,h,feet);
    return x,z,walk_sill(x,z,feet,h);
}
// A step in the air may enter a wall whose top is less than .351 above the feet,
// and only the middle of the body landed on it. A jump that fell short sank into
// the wall. The rim of a falling body lands on that top too, if it fits there.
// Bodies that only touch the side fall past.
WALK_CATCH :: WALK_RADIUS-0.01;
walk_catch :: (x:float64,z:float64,floor_y:float64,feet:float64,crouch:float64)->float64 {
    if !walk_world || floor_y>=feet return floor_y;
    height:=1.74-crouch*0.48; skip6,tucked:=walk_window(x,z,feet,height); if tucked return floor_y;
    best:=feet; found:bool;
    for index:walk_run(walk_world,x,z) {
        f:=*land_faces[index];
        if (f.flags&(FACE_TOP|FACE_SHELL|FACE_TERRAIN))!=FACE_TOP || walk_outside(f,x,z,WALK_CATCH) || !walk_solid(f) continue;
        ok,h,u,v:=walk_support_height(f,x,z,best,feet+0.351);
        if !ok || (u-x)*(u-x)+(v-z)*(v-z)>=WALK_CATCH*WALK_CATCH continue;
        best=h; found=true;
    }
    if !found || !walk_step(x,z,0,0,best,height,false,false).ok return floor_y;
    return best;
}
// Highest rise allowed this tick. Nine probes sweep the crown both ways.
WALK_OPEN :: 1000000000.0;
walk_ceiling :: (x:float64,z:float64,ground_y:float64,air:float64,crouch:float64)->float64 {
    if !walk_world return WALK_OPEN;
    height,tucked:=walk_window(x,z,ground_y+air,1.79-0.48*crouch,true);
    head:=ground_y+air+height; lo:=head-0.12; hi:=head+0.16;
    hit:float64=WALK_OPEN;
    crown:=[2]float64.[.[0,0],.[0.17,0],.[-0.17,0],.[0,0.17],.[0,-0.17],.[0.12,0.12],.[-0.12,0.12],.[0.12,-0.12],.[-0.12,-0.12]];
    for o:crown {
        u:=x+o[0]; v:=z+o[1];
        up:=walk_ray(u,lo,v,hi); down:=walk_ray(u,hi,v,lo);
        pane:=walk_roof(u,v,hi,lo);
        if pane>lo && pane<hit hit=pane;
        if up!=WALK_NONE && up<hit hit=up;
        if down!=WALK_NONE && down<hit hit=down;
    }
    if tucked { ok,edge:=walk_crown(x,z,lo,hi); if ok && edge<hit hit=edge; }
    if hit==WALK_OPEN return hit;
    limit:=air+hit-head-0.01; if limit<0 limit=0;
    return limit;
}
walk_clear :: (p:*Walker,height:float64)->bool {
    if !walk_world return true;
    level:=cast(float64)p.ground;
    hit:=walk_ray(p.x,level+0.45,p.z,level+height);
    if hit!=WALK_NONE return false;
    pane:=walk_roof(p.x,p.z,level+height,level+0.45);
    return pane<=level+0.45;
}
// The first wall or ground on a short line, from its front or also from behind
walk_segment :: (start:[3]float64,delta:[3]float64,two_sided:bool)->float64 {
    if !walk_world return 1;
    a:V3; d:V3;
    for k:0..2 { a[k]=cast(float)start[k]; d[k]=cast(float)delta[k]; }
    limit:=cover_ray(a,d,1,two_sided);
    crate:=supply_fraction(a,d); if crate<limit limit=crate;
    return limit;
}
// First leaf or unbroken pane along a ray. Fractions of delta.
walk_panel_hit :: (start:[3]float64,delta:[3]float64,limit:float64)->int,float64,float64,float64 {
    w:=walk_world; found:= -1; best:=limit; along,height:float64;
    if !w return found,best,along,height;
    for i:0..w.panel_count-1 {
        index:=cast(int)w.panels[i]; p:=*solid_panels[index];
        if p.kind==PANEL_PANE && net_breaks[p.key] continue;
        x:=start[0]-p.base[0]; y:=start[1]-p.base[1]; z:=start[2]-p.base[2];
        if x>8 || x< -8 || z>8 || z< -8 continue;
        u,v,n:=panel_axes(index);
        if !p.roof && !p.tilted n=.[u[2],0,-u[0]];
        dot:=delta[0]*n[0]+delta[1]*n[1]+delta[2]*n[2];
        if dot<0.0000001 && dot> -0.0000001 continue;
        t:= -(x*n[0]+y*n[1]+z*n[2])/dot;
        if t<=0 || t>=best continue;
        hx:=x+delta[0]*t; hy:=y+delta[1]*t; hz:=z+delta[2]*t;
        a:=hx*u[0]+hy*u[1]+hz*u[2]; b:=hx*v[0]+hy*v[1]+hz*v[2];
        if a<0 || a>p.width || b<0 || b>p.height continue;
        found=index; best=t; along=a; height=b;
    }
    return found,best,along,height;
}
// town.camera. Clip the chase arm and the corners of the near plane.
walk_arm_clip :: (x:float,y:float,z:float,dx:float,dy:float,dz:float)->float {
    if !walk_world return 1;
    d:=sqrt_fn(cast(float64)(dx*dx+dy*dy+dz*dz));
    if d<0.0001 return 1;
    start:=float64.[x,y,z]; arm:=float64.[dx,dy,dz];
    skip7,t:=walk_panel_hit(start,arm,1);
    limit:=t*d;
    flat:=sqrt_fn(cast(float64)(dx*dx+dz*dz));
    for i:0..4 {
        o:[3]float64;
        if i {
            if flat<=0.001 break;
            sx:=dz/flat; sz:= -dx/flat; side:float64=1; if i&1 side= -1;
            k:=0.075/d; if i<3 k= -k;
            o=.[0.115*side*sx+k*sz*dy,k*flat,0.115*side*sz-k*sx*dy];
        }
        reach:=float64.[arm[0]+o[0],arm[1]+o[1],arm[2]+o[2]];
        f:=walk_segment(start,reach,true);
        if f>=1 continue;
        depth:=f*(reach[0]*dx+reach[1]*dy+reach[2]*dz)/d;
        if depth<limit limit=depth;
    }
    if limit>=d return 1;
    if limit<0.15 return 0;
    return cast(float)((limit-0.15)/d);
}
// How far a hand reaches for a door, a car or loot, and how far the camera
// looks for them. The owner asked for more than the original 2.25 m, twice.
HAND_REACH :: 3.2; EYE_REACH :: 6.4;
// Door under the crosshair. Both the camera and the hand need a clear line.
walk_door :: (p:*Walker)->int {
    if !walk_world || p.roll return -1;
    look:=walk_look(p);
    cx,cy,cz:=walk_camera(p);
    reach:float64=EYE_REACH;
    cam:=float64.[cx,cy,cz]; ray:=float64.[look[0]*reach,look[1]*reach,look[2]*reach];
    index,t:=walk_panel_hit(cam,ray,1);
    if index<0 || solid_panels[index].kind!=PANEL_DOOR return -1;
    hit:[3]float64; hand:=float64.[p.x,p.ground+p.y+1.5-0.56*p.crouch-1.2*p.flat,p.z]; d:[3]float64;
    for k:0..2 { hit[k]=cam[k]+ray[k]*t; d[k]=hit[k]-hand[k]; }
    if d[0]*d[0]+d[1]*d[1]+d[2]*d[2]>HAND_REACH*HAND_REACH || !walk_line(cam,hit) || !walk_line(hand,hit) return -1;
    other:=walk_panel_hit(hand,d,0.99);
    if other>=0 && other!=index return -1;
    return index;
}
walk_line :: (a:[3]float64,b:[3]float64)->bool {
    d:=float64.[b[0]-a[0],b[1]-a[1],b[2]-a[2]];
    len:=sqrt_fn(d[0]*d[0]+d[1]*d[1]+d[2]*d[2]);
    if len<0.08 return true;
    s:=1-0.06/len;
    for *v:d v.*=v.**s;
    return walk_segment(a,d,true)>=1;
}

// bodies.lua. Other players are upright cylinders that clip only the mover.
Walk_Body :: struct { x,z,low,high:float64; }
walk_bodies:[NET_SLOTS]Walk_Body;
walk_body_count:int;
WALK_WIDTH :: 2*0.27;
walk_height_of :: (p:*Walker)->float64 { return 1.74-0.48*p.crouch-1.13*p.flat; }
walk_body_add :: (q:*Walker) {
    if walk_body_count>=walk_bodies.count return;
    low:=cast(float64)q.ground+q.y;
    walk_bodies[walk_body_count]=.{q.x,q.z,low,low+walk_height_of(q)}; walk_body_count+=1;
}
// Only someone within a tick's reach can touch p.
walk_body_near :: (p:*Walker,q:*Walker,reach:float=3) {
    dx:=q.x-p.x; dz:=q.z-p.z;
    if dx<reach && dx> -reach && dz<reach && dz> -reach walk_body_add(q);
}
walk_crosses :: (p:*Walker,x0:float64,z0:float64,q:*Walk_Body,x:float64,z:float64,ground_y:float64)->bool {
    if q.x<x0-WALK_WIDTH && q.x<x-WALK_WIDTH return false;
    if q.x>x0+WALK_WIDTH && q.x>x+WALK_WIDTH return false;
    if q.z<z0-WALK_WIDTH && q.z<z-WALK_WIDTH return false;
    if q.z>z0+WALK_WIDTH && q.z>z+WALK_WIDTH return false;
    lo:=cast(float64)p.ground+p.y; dest:=lo; if ground_y>dest dest=ground_y;
    if dest+walk_height_of(p)<=q.low+0.002 || q.high<=lo+0.002 return false;
    ax:=x0-q.x; az:=z0-q.z; dx:=x-x0; dz:=z-z0;
    span:=dx*dx+dz*dz; if span<0.000000000001 span=0.000000000001;
    t:= -(ax*dx+az*dz)/span; if t<0 t=0; if t>1 t=1;
    r2:=WALK_WIDTH*WALK_WIDTH-0.000001;
    if ax*ax+az*az<r2 && ax*dx+az*dz>=0 return false;
    u:=ax+t*dx; v:=az+t*dz;
    return u*u+v*v<r2;
}
walk_bodies_move :: (p:*Walker,x0:float64,z0:float64,dx:float64,dz:float64)->float64,float64,float64 {
    low:=cast(float64)p.crouch+p.flat*2.36;
    walk_lift=ifx walk_choices && p.y>0 && p.forward< -0.5 then WALK_BACK_LIFT else 0.0; defer walk_lift=0;
    x,z,h:=walk_move(x0,z0,dx,dz,p.ground,p.y,low);
    slid:=false;
    for i:0..walk_body_count-1 {
        q:=*walk_bodies[i];
        if !walk_crosses(p,x0,z0,q,x,z,h) continue;
        slid=true;
        ax:=x0-q.x; az:=z0-q.z; len:=sqrt_fn(ax*ax+az*az);
        if len<0.00001 return x0,z0,cast(float64)p.ground;
        ax/=len; az/=len;
        fix:=WALK_WIDTH-((x-q.x)*ax+(z-q.z)*az);
        x,z,h=walk_move(x0,z0,x-x0+ax*fix,z-z0+az*fix,p.ground,p.y,low);
    }
    if slid for i:0..walk_body_count-1
        if walk_crosses(p,x0,z0,*walk_bodies[i],x,z,h) return x0,z0,cast(float64)p.ground;
    return x,z,h;
}
walk_bodies_vertical :: (p:*Walker,old_feet:float) {
    tall:=walk_height_of(p);
    for i:0..walk_body_count-1 {
        q:=*walk_bodies[i];
        dx:=p.x-q.x; dz:=p.z-q.z;
        if dx*dx+dz*dz>=WALK_WIDTH*WALK_WIDTH-0.000001 continue;
        feet:=cast(float64)p.ground+p.y;
        if old_feet>=q.high-0.003 && feet<q.high { p.y=cast(float)(q.high-p.ground); p.vy=0; }
        else if old_feet+tall<=q.low+0.003 && feet+tall>q.low {
            p.y=cast(float)(q.low-tall-p.ground); if p.y<0 p.y=0;
            p.vy=0;
        }
    }
}
// vehicle.lua car.support. Nine vertical probes under the foot disk against
// the source cruiser mesh, so hood, cabin and trunk differ in height.
walk_car_top :: (x:float64,z:float64)->float64 {
    best:float64=WALK_NONE;
    for i:0..fleet_count-1 {
        c:=*net_vehicles[fleet_ids[i]]; dx:=x-c.x; dz:=z-c.z;
        if dx*dx+dz*dz>16 || c.damage>=100000 continue;
        h:=walk_roof_of(c,x,z); if h>best best=h;
    }
    return best;
}
walk_roof_of :: (c:*Vehicle_Frame,x:float64,z:float64)->float64 {
    best:float64=WALK_NONE; k:=*car_kinds[c.kind];
    u,v:=car_into(c.angle,x-c.x,z-c.z);
    if d_abs(u)>=k.width+0.65 || d_abs(v)>=k.length+0.65 return best;
    feet:=[2]float.[.[0,0],.[0.2,0],.[-0.2,0],.[0,0.2],.[0,-0.2],.[0.14,0.14],.[0.14,-0.14],.[-0.14,0.14],.[-0.14,-0.14]];
    for o:feet {
        t:=chassis_ray(c,.[cast(float)x+o[0],c.y+4,cast(float)z+o[1]],.[0,-7,0]);
        if t<1 && c.y+4-7*t>best best=c.y+4-7*t;
    }
    return best;
}
