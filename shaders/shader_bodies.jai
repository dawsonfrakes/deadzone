//
// Whatever hangs on bones
//

spun :: (q:Vector4,v:Vector3)->Vector3 { t:=cross(q.xyz,v)*2.0; return v+t*q.w+cross(q.xyz,t); }
half_of :: (n:u32,at:u32)->float { return cast(float)cast(int)((n>>at)&65535); }
// A direction out of 24 bits, and one across it that has been turned by so much. As turned_normal() in .pack/bake_bodies.py
unfolded :: (n:u32)->Vector3 {
    x:=cast(float)cast(int)(n&4095)/2047.5-1; y:=cast(float)cast(int)((n>>12)&4095)/2047.5-1; z:=1-abs(x)-abs(y); t:=max(-z,0);
    return normalize(Vector3.{x-(ifx x>=0 then t else -t),y-(ifx y>=0 then t else -t),z});
}
around :: (n:Vector3,angle:float)->Vector3 {
    s:=ifx n.z>=0 then 1.0 else -1.0; a:=-1/(s+n.z); b:=n.x*n.y*a;
    return Vector3.{1+s*n.x*n.x*a,s*b,-s*n.x}*cos(angle)+Vector3.{b,s+n.y*n.y*a,-n.y}*sin(angle);
}
body_surface :: (vertex:int,thing:int)->Surface {
    c:=card_body_corners[cast(int)card_body_order[vertex]]; b:=card_bodies[thing];
    first:=cast(int)(b.bone&65535); step:=exp((cast(float)cast(int)(b.bone>>16)-20)*0.693147);
    o:=Vector3.{half_of(c.a,0)-32768,half_of(c.a,16)-32768,half_of(c.b,0)-32768}*step; n:=unfolded(c.d); t:=around(n,cast(float)cast(int)(c.e&32767)*0.000191748); p,m,a:Vector3;
    w2:=byte_of(c.b,2); w3:=byte_of(c.b,3); w4:=byte_of(c.f,3); weights:=Vector4.{1-w2-w3-w4,w2,w3,w4};
    for i:0..3 {
        w:=ifx i==0 then weights.x else ifx i==1 then weights.y else ifx i==2 then weights.z else weights.w; if w<=0.001 continue;
        j:=(c.f>>(cast(u32)(i*6)))&63; bone:=card_bones[first+cast(int)j];
        p+=(spun(bone.turn,o)+bone.at.xyz)*w; m+=spun(bone.turn,n)*w; a+=spun(bone.turn,t)*w;
    }
    s:Surface; s.position=p; s.normal=normalize(m); u:=normalize(a);
    s.tangent=.{u.x,u.y,u.z,ifx ((c.e>>15)&1)!=0 then -1.0 else 1.0};
    s.uv=.{half_of(c.c,0)/65535,half_of(c.c,16)/65535}; s.color=.{byte_of(c.e,2)*b.red,byte_of(c.e,3)*b.green,byte_of(c.d,3)*b.blue,1};
    s.rough=1; s.metal=1; s.open=1; s.screen=to_screen(p); return s;
}
body_corner :: (vertex:int,thing:int)->Surface { return body_surface(vertex,thing); } @Vertices
// One's own hands are in front of every wall.
hand_corner :: (vertex:int,thing:int)->Surface { s:=body_surface(vertex,thing); s.screen.z=mix(s.screen.z,s.screen.w,0.55); return s; } @Vertices

car_glass :: (s:Surface)->Vector4 {
    t:=s; t.rough=0.05; t.metal=0; t.open=1; t.normal=normalize(s.normal); view:=normalize(frame.eye-s.position); if dot(t.normal,view)<0 t.normal=t.normal*-1.0;
    c:=lit(t,.{0.10,0.13,0.14,1}); c.w=0.38+0.5*pow(1-abs(dot(t.normal,view)),4); return c;
} @Shader
