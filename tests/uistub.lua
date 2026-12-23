-- A strict stand-in for the game's UI: positions are worked out from the
-- anchors, methods the game lacks are nil, and only frame templates known to
-- exist on this client may be used. No drawing.
local TPL = { BasicFrameTemplateWithInset=1, UIPanelButtonTemplate=1, UICheckButtonTemplate=1, InputBoxTemplate=1,
  WowStyle1DropdownTemplate=1, UIPanelScrollFrameTemplate=1, SecureActionButtonTemplate=1 }
local unpack = unpack or table.unpack
local U = { all = {}, menus = 0, now = 1000 }
local all, timers = U.all, {}
local NOOP = {}
for w in ([[SetFrameStrata SetToplevel SetClampedToScreen EnableMouse SetMovable RegisterForDrag StartMoving StopMovingOrSizing
 UnregisterAllEvents SetBlendMode SetWordWrap SetJustifyV SetHitRectInsets SetAutoFocus SetFrameLevel RegisterForClicks
 EnableMouseWheel EnableKeyboard SetNumeric AddDoubleLine ClearLines SetNormalFontObject SetHighlightFontObject SetDisabledFontObject SetDrawLayer SetUserPlaced SetDesaturated SetScale SetCountInvertSwipe SetMaxLetters SetShadowOffset
 AddLine SetOwner SetItemByID SetSpellByID SetAttribute SetHighlightTexture SetNonSpaceWrap SetFont SetIgnoreParentAlpha]]):gmatch("%S+") do NOOP[w]=true end
local M = {}
local function new(kind, name, parent, tpl)
  local o = setmetatable({ kind=kind, name=name, parent=parent, tpl=tpl, pts={}, shown=true, scripts={}, hooks={}, kids={}, alpha=1, enabled=true },
    { __index=function(_,k) if M[k] then return M[k] end if NOOP[k] then return function() end end end })
  all[#all+1]=o; if parent then parent.kids[#parent.kids+1]=o end; if name then _G[name]=o end; return o end
function M:SetSize(w,h) self.w,self.h=w,h end  function M:SetWidth(w) self.w=w end  function M:SetHeight(h) self.h=h end
function M:ClearAllPoints() self.pts={} end   function M:SetAllPoints() self.pts={{"TOPLEFT",self.parent,"TOPLEFT",0,0},{"BOTTOMRIGHT",self.parent,"BOTTOMRIGHT",0,0}} end
function M:SetPoint(p,a,b,c,d) local rel,rp,x,y
  if type(a)=="number" then rel,rp,x,y=self.parent,p,a,b elseif a==nil then rel,rp,x,y=self.parent,p,0,0
  elseif type(b)=="number" then rel,rp,x,y=a,p,b,c else rel,rp,x,y=a,b or p,c or 0,d or 0 end
  if type(rel)=="string" then rel=_G[rel] end assert(rel~=self,"anchored to itself")
  for i,q in ipairs(self.pts) do if q[1]==p then table.remove(self.pts,i) break end end
  self.pts[#self.pts+1]={p,rel,rp,x,y} end
function M:GetPoint() local q=self.pts[1] if q then return unpack(q) end end
local FS={GameFontNormalHuge=20,GameFontNormalLarge=16,GameFontHighlightLarge=16,GameFontNormal=12,GameFontHighlight=12,GameFontHighlightSmall=10,GameFontDisableSmall=10}
local function plain(t) return (tostring(t or ""):gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r",""):gsub("|T.-|t","  ")) end
local function tw(t,s) local n=0 for ch in plain(t):gmatch("[%z\1-\127\194-\244][\128-\191]*") do n=n+(ch:match("[iljtfr.,:;'|!() ]") and .32 or ch:match("[MWmw]") and .82 or ch:match("%u") and .64 or .54) end return n*s end
local HF={LEFT=0,TOPLEFT=0,BOTTOMLEFT=0,RIGHT=1,TOPRIGHT=1,BOTTOMRIGHT=1,CENTER=.5,TOP=.5,BOTTOM=.5}
local VF={TOP=0,TOPLEFT=0,TOPRIGHT=0,BOTTOM=1,BOTTOMLEFT=1,BOTTOMRIGHT=1,LEFT=.5,RIGHT=.5,CENTER=.5}
local busy={}
local function rect(o) -- x1,y1,x2,y2 (y down)
  if o==UIParent then return 0,0,1600,900 end
  assert(not busy[o],"anchor loop") busy[o]=true
  local xs,ys={}, {}
  for _,q in ipairs(o.pts) do local a,b,c,d=rect(q[2]) local x=a+(c-a)*HF[q[3]]+q[4] local y=b+(d-b)*VF[q[3]]-q[5]
    local explicitH=q[1]~="TOP" and q[1]~="BOTTOM" and true; if explicitH or #o.pts==1 then xs[#xs+1]={HF[q[1]],x} end ys[#ys+1]={VF[q[1]],y,q[1]} end
  busy[o]=nil
  if #o.pts==0 then return 0,0,0,0,true end
  local w,h=o.w,o.h
  local function span(t) local lo,hi for _,e in ipairs(t) do if e[1]==0 then lo=e[2] elseif e[1]==1 then hi=e[2] end end return lo,hi end
  local x1,x2=span(xs); local yv={} for _,e in ipairs(ys) do if not((e[3]=="LEFT" or e[3]=="RIGHT") and #ys>1) then yv[#yv+1]=e end end
  if #yv==0 then yv=ys end
  local y1,y2=span(yv)
  if o.kind=="FontString" then local s=FS[o.font] or 10
    if x1 and x2 then w=x2-x1 end o.lines=1
    local full=tw(o.text,s) if (w or 0)>0 and full>w and not o.nowrap then o.lines=math.ceil(full/w*1.03) end
    if not w or w==0 then w=full end h=o.lines*(s+2) end
  if x1 and x2 then w=x2-x1 end if y1 and y2 then h=y2-y1 end
  w=w or 0 h=h or 0
  if not x1 then local e=xs[1] or {0,0} x1=x2 and x2-w or e[2]-w*e[1] end
  if not y1 then local e=yv[1] y1=y2 and y2-h or e[2]-h*e[1] end
  return x1,y1,x1+w,y1+h end
function M:GetWidth() if self.w then return self.w end local a,_,c=rect(self) return c-a end
function M:GetHeight() if self.h then return self.h end local _,b,_,d=rect(self) return d-b end
function M:SetScript(n,f) self.scripts[n]=f self.hooks[n]={} end  function M:GetScript(n) return self.scripts[n] end
function M:HookScript(n,f) self.hooks[n]=self.hooks[n] or {} table.insert(self.hooks[n],f) end
local function fire(o,n,...) if o.scripts[n] then o.scripts[n](o,...) end for _,f in ipairs(o.hooks[n] or {}) do f(o,...) end end
function M:Show() local w=self.shown self.shown=true if not w then fire(self,"OnShow") end end
function M:Hide() local w=self.shown self.shown=false if w then fire(self,"OnHide") end end
function M:SetShown(v) if v then self:Show() else self:Hide() end end
function M:IsShown() return self.shown end
local function vis(o) while o do if not o.shown then return false end o=o.parent end return true end
M.IsVisible=vis
function M:SetText(t) self.text=t end function M:GetText() return self.text or "" end
function M:SetTextColor(r,g,b) self.col={r,g,b} end function M:SetVertexColor() end
function M:SetFontObject(f) self.font=f end function M:SetJustifyH(j) self.just=j end
function M:SetWordWrap(v) self.nowrap=not v end
function M:GetStringWidth() return tw(self.text,FS[self.font] or 10) end
function M:SetColorTexture(r,g,b,a) self.fill={r,g,b,a or 1} self.tex=nil end function M:SetTexture(t) self.tex=t self.fill=nil end
function M:SetTexCoord() end function M:SetAlpha(a) self.alpha=a end
function M:CreateTexture(n,layer) local t=new("Texture",n,self) t.layer=layer return t end
function M:CreateFontString(n,layer,f) local t=new("FontString",n,self) t.font=f return t end
for _,s in ipairs{"Normal","Pushed","Disabled","Highlight"} do
  M["Set"..s.."Texture"]=function(self,p) local t=self["_"..s] or new("Texture",nil,self) self["_"..s]=t t:SetAllPoints() t.tex=p t.state=s end
  M["Get"..s.."Texture"]=function(self) return self["_"..s] end end
function M:LockHighlight() self.locked=true end function M:UnlockHighlight() self.locked=false end
function M:SetEnabled(v) self.enabled=v and true or false end function M:Enable() self.enabled=true end function M:Disable() self.enabled=false end
function M:SetChecked(v) self.checked=v and true or false end function M:GetChecked() return self.checked end
function M:HasFocus() return false end function M:ClearFocus() end function M:Click() fire(self,"OnClick","LeftButton") end
function M:IsMouseOver() return false end function M:GetFrameLevel() return 1 end
function M:RegisterEvent(e) self.ev=self.ev or {} self.ev[e]=true end M.RegisterUnitEvent=M.RegisterEvent
function M:UnregisterEvent(e) if self.ev then self.ev[e]=nil end end
function M:SetScrollChild(c) self.child=c if #c.pts==0 then c.pts={{"TOPLEFT",self,"TOPLEFT",0,0}} end end
function M:GetVerticalScroll() return 0 end function M:SetVerticalScroll() end
function M:GetCenter() local a,b,c,d=rect(self) return (a+c)/2,900-(b+d)/2 end function M:GetEffectiveScale() return 1 end
function M:CreateAnimationGroup() local g={on=false} function g.CreateAnimation() return setmetatable({},{__index=function(_,k) if k:match("^Set") then return function() end end end}) end
  function g.SetLooping() end function g.SetScript() end function g:Play() self.on=true end function g:Stop() self.on=false end function g:IsPlaying() return self.on end return g end
function M:IsOwned() return false end
function M:SetupMenu(g) assert(self.kind=="DropdownButton","SetupMenu on "..self.kind) self.gen=g self:GenerateMenu() end
function M:GenerateMenu() assert(self.gen,"GenerateMenu before SetupMenu") U.menus=U.menus+1 self.items={} self.text="?"
  self.gen(self,{SetScrollMode=function() self.scrolling=true end,CreateRadio=function(_,t,is,set,v) assert(type(t)=="string") if is(v) then self.text=t end self.items[#self.items+1]={t,is,set,v} end}) end
UIParent=new("Frame","UIParent") GameTooltip=new("GameTooltip","GameTooltip") GameTooltip_Hide=function() end
CreateFrame=function(kind,name,parent,tpl) if tpl then for t in tpl:gmatch("[^, ]+") do assert(TPL[t],"template not on the known list: "..t) end end
  local f=new(kind,name,parent,tpl) if tpl=="WowStyle1DropdownTemplate" then assert(kind=="DropdownButton") f.h=25 end if tpl=="UICheckButtonTemplate" then f.w,f.h=32,32 end return f end
UISpecialFrames={} tinsert=table.insert
wipe=function(t) for k in pairs(t) do t[k]=nil end return t end
strtrim=function(s) return (s:gsub("^%s+",""):gsub("%s+$","")) end
strjoin=function(sep,...) return table.concat({...},sep) end
tostringall=function(...) local t={...} for i=1,select("#",...) do t[i]=tostring(t[i]) end return unpack(t,1,select("#",...)) end
CopyTable=function(t) local c={} for k,v in pairs(t) do c[k]=type(v)=="table" and CopyTable(v) or v end return c end
SlashCmdList={} GetTime=function() return U.now end
InCombatLockdown=function() return U.combat==true end IsShiftKeyDown=function() return U.shift==true end
C_Timer={After=function(d,f) timers[#timers+1]={t=U.now+d,f=f} end,NewTicker=function(_,f) U.tick=f end} -- a test runs the ticker itself: U.tick()
Settings={RegisterCanvasLayoutCategory=function() return {} end,RegisterAddOnCategory=function() end}
U.chat={} print=function(...) U.chat[#U.chat+1]=strjoin(" ",tostringall(...)) end

function U.said(text) for _,l in ipairs(U.chat) do if l:find(text,1,true) then return true end end return false end
-- Lets time pass, running the timers that fall due.
function U.pump(sec) local stop=U.now+(sec or 0.5)
  while U.now<stop do U.now=U.now+0.05 local due={}
    for i=#timers,1,-1 do if timers[i].t<=U.now then table.insert(due,1,table.remove(timers,i)) end end
    for _,t in ipairs(due) do t.f() end end end
function U.event(e,...) for _,o in ipairs(all) do if o.ev and o.ev[e] and o.scripts.OnEvent then o.scripts.OnEvent(o,e,...) end end end
local function inside(o,p) while o do if o==p then return true end o=o.parent end return false end
local function clip(o) while o do if o.kind=="ScrollFrame" then return o end o=o.parent end end
-- Texts and controls that cover each other (what a scroll frame hides does
-- not count against things outside it).
function U.overlaps(root,tag) local L={} for _,o in ipairs(all) do if inside(o,root) and vis(o) and (o.kind=="FontString" and plain(o.text)~="" or o.kind=="DropdownButton" or o.tpl=="UIPanelButtonTemplate" or o.tpl=="UICheckButtonTemplate" or o.kind=="EditBox") then local x,y,x2,y2=rect(o) L[#L+1]={o,x,y,x2,y2} end end
  local n=0 for i=1,#L do for j=i+1,#L do local a,b=L[i],L[j] if clip(a[1])==clip(b[1]) and a[2]<b[4]-2 and b[2]<a[4]-2 and a[3]<b[5]-2 and b[3]<a[5]-2 then n=n+1 io.write("  overlap in ",tag,": ",plain(a[1].text or a[1].kind):sub(1,40)," | ",plain(b[1].text or b[1].kind):sub(1,40),"\n") end end end return n end
U.inside,U.vis,U.fire,U.plain=inside,vis,fire,plain
function U.find(root,text) for _,o in ipairs(all) do if inside(o,root) and vis(o) and o.scripts.OnClick and plain(o.text)==text then return o end end end
-- Clicks everything visible in a window once and picks every menu entry.
function U.clickAll(root,skip) local clicks=0
  for k=1,#all do local o=all[k]
    if inside(o,root) and vis(o) and not (skip and skip(o)) then
      if o.kind=="DropdownButton" then
        for m=1,o.enabled and #o.items or 0 do local it=o.items[m]
          if it then it[3](it[4]) U.pump(0.5) clicks=clicks+1
            if vis(o) and o.enabled then assert(o.text==it[1],"menu shows "..tostring(o.text).." after picking "..it[1]) end end end
      elseif o.enabled then
        for _,s in ipairs{"OnEnter","OnLeave"} do if o.scripts[s] then o.scripts[s](o) end end
        if o.scripts.OnMouseWheel then o.scripts.OnMouseWheel(o,-1) end
        if o.scripts.OnEnterPressed then o.scripts.OnEnterPressed(o) end
        if o.scripts.OnClick then if o.kind=="CheckButton" then o.checked=not o.checked end o:Click() U.pump(0.5) clicks=clicks+1 end
      end end end
  return clicks end
return U
