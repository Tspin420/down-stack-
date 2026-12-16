shader_type canvas_item;
render_mode unshaded;
uniform vec3 accent=vec3(0.18,1.0,0.48);
uniform bool home=false;
void fragment(){
    vec2 p=UV*vec2(1440.0,810.0);
    vec2 origin=home?vec2(720.0,330.0):vec2(355.0,343.0);
    vec2 q=(p-origin)/(home?vec2(552.0,297.0):vec2(418.0,288.0));
    float field=exp(-dot(q,q)*1.8);
    vec2 grid=abs(fract((p-origin)/40.0+0.5)-0.5)*40.0;
    vec2 aa=max(fwidth(p),vec2(0.33));
    float wire=(1.0-smoothstep(0.19,0.99*max(aa.x,aa.y),min(grid.x,grid.y)));
    float points=1.0-smoothstep(0.58,1.25*max(aa.x,aa.y),max(grid.x,grid.y));
    vec3 ground=vec3(0.009,0.014,0.025);
    ground+=field*(accent*0.026+vec3(0.006,0.008,0.017));
    ground+=wire*field*(vec3(0.058,0.095,0.115)+accent*0.041);
    ground+=points*field*(vec3(0.09,0.10,0.15)+accent*0.15);
    float lift=exp(-dot((p-vec2(820,467))/vec2(880,370),(p-vec2(820,467))/vec2(880,370))*2.0);
    ground+=lift*vec3(0.005,0.008,0.014);
    COLOR=vec4(ground,1);
}
