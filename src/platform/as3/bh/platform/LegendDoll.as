package bh.platform
{
   import flash.display.MovieClip;

   public final class LegendDoll
   {
      public var doll:PaperDoll;
      public var anim:String = null;
      private var posed:Boolean = false;

      public function LegendDoll()
      {
      }

      public static function build(holder:MovieClip, costume:CostumeType, scheme:ColorSchemeType, built:String, names:Array,
         item:ItemType, x:Number, y:Number, scale:Number, what:String) : LegendDoll
      {
         var out:LegendDoll = new LegendDoll();
         try
         {
            out.doll = new PaperDoll(ScreenManager.owner,holder,null,x,y,null,scale);
            PaperDoll.BuildBasicPaperDoll(costume,scheme,costume.var_7417,costume.mWeaponSkinValues,out.doll,built,null,null,item);
            for each(var nm:String in names)
            {
               if(nm != null && out.doll.mGfx != null && out.doll.mGfx.mSeq.mAnimDef.GetMove(nm) != null)
               {
                  out.anim = nm;
                  break;
               }
            }
            return out;
         }
         catch(e:Error)
         {
            ErrorLog.write(what + ": the legend's doll failed: " + e + " " + e.getStackTrace());
            out.clear();
         }
         return null;
      }

      public function play(fallback:String) : void
      {
         if(doll != null)
         {
            doll.method_39(anim != null ? anim : fallback,true,true);
            doll.ShowPaperDoll();
         }
      }

      public function pose(frame:int) : void
      {
         if(doll == null || anim == null)
         {
            return;
         }
         try
         {
            var first:Boolean = !posed;
            if(first)
            {
               doll.PlayAnimation(anim,false,true);
               posed = true;
            }
            var last:int = int(doll.mGfx.mSeq.mCurrentMove.mFrameCount);
            doll.method_1319(anim,uint(Math.max(0,Math.min(frame,last))),1,false);
            if(first)
            {
               doll.ShowPaperDoll();
            }
         }
         catch(e:Error)
         {
         }
      }

      public function clear() : void
      {
         if(doll != null)
         {
            try
            {
               doll.DestroyPaperDoll();
            }
            catch(e:Error)
            {
            }
            doll = null;
         }
      }
   }
}
