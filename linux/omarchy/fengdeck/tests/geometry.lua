local g=dofile("geometry.lua")
local rect=g.work_area({x=-960,y=0,width=1200,height=900,scale=1.25,transform=0,
                        reserved={top=32,left=3,right=10,bottom=5}})
assert(rect.x==-957 and rect.y==32 and rect.w==947 and rect.h==683)
local rot=g.work_area({x=400,y=-200,width=1080,height=1920,scale=1.5,transform=1,
                       reserved={top=40,left=10,right=15,bottom=20}})
assert(rot.x==410 and rot.y==-160 and rot.w==1255 and rot.h==660)
for _,area in ipairs({rect,rot,{x=0,y=0,w=1512,h=910},{x=0,y=0,w=320,h=280}}) do
    local single=g.slots(area,1)[1]
    assert(single.w >= area.w * .93 and single.h >= area.h * .90)
    for _,n in ipairs({0,1,3,9,15,40}) do
        local slots=g.slots(area,n)
        assert(#slots==n)
        for i,b in ipairs(slots) do
            assert(b.w==single.w and b.h==single.h)
            assert(b.x>=area.x and b.y>=area.y and b.x+b.w<=area.x+area.w and b.y+b.h<=area.y+area.h)
            if i>1 then assert(b.x>=slots[i-1].x and b.y>=slots[i-1].y) end
        end
    end
end
print("Geometry: PASS (reserved edges, negative origin, fractional scale, rotation, 0–40 cards)")
