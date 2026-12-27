; The glass panel. It shows a blurred copy of the wallpaper, shifted so that it
; lines up with the real wallpaper behind the skin - frosted glass without plugins.
; Every skin defines PanelH and includes this file before its own meters.

[GlassMask]
Meter=Shape
Shape=Rectangle 0,0,#PanelW#,#PanelH#,#Radius# | Fill Color 255,255,255,255 | StrokeWidth 0

[GlassFrost]
Meter=Image
ImageName=#@#Backdrops\#Backdrop#
X=(([$DisplayX]-[$SkinX])/[$SkinZoomFactor])
Y=(([$DisplayY]-[$SkinY])/[$SkinZoomFactor])
W=([$DisplayW]/[$SkinZoomFactor])
H=([$DisplayH]/[$SkinZoomFactor])
PreserveAspectRatio=2
DynamicVariables=1
Container=GlassMask

[GlassTint]
Meter=Shape
X=0
Y=0
Shape=Rectangle 0.75,0.75,(#PanelW#-1.5),(#PanelH#-1.5),(#Radius#-0.75) | Fill LinearGradient Tint | StrokeWidth 1.5 | Stroke LinearGradient Rim
Tint=90 | #TintBottom# ; 0.0 | #TintTop# ; 1.0
Rim=110 | #RimBottom# ; 0.0 | #RimBottom# ; 0.45 | #RimTop# ; 1.0
