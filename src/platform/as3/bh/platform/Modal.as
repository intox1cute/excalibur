package bh.platform
{
   import flash.display.MovieClip;
   import flash.text.TextField;

   public final class Modal
   {
      private static var labels:Object = {};

      private static var nextLabel:int = 0;

      private static var shown:Array = null;

      private static var shownTitle:String = null;

      private static var shownConfig:Object = null;

      private static const LONG_TEXT:int = 60;

      public function Modal()
      {
      }

      public static function show(title:String, text:String, buttons:Array = null, long:Boolean = false, escape:Boolean = true) : Boolean
      {
         try
         {
            if(buttons == null || buttons.length == 0)
            {
               buttons = [{"label":"Close"}];
            }
            shown = buttons;
            shownTitle = title;
            var c:class_460 = new class_460();
            shownConfig = c;
            c.var_15172 = long || text != null && (text.length > LONG_TEXT || text.indexOf("\n") >= 0) ? class_457.Long :
               class_457.Normal;
            c.var_775 = null;
            c.var_8153 = title;
            c.var_4200 = null;
            c.var_10354 = text;
            c.var_5067 = 16316921;
            if(buttons.length == 1)
            {
               c.buttonMode = class_458.OneButton;
               c.var_5146 = key(buttons[0].label);
               c.var_3682 = action(buttons[0]);
               c.var_12973 = escape ? class_459.LeftOrMiddleCallback : class_459.NoEscape;
            }
            else
            {
               c.buttonMode = class_458.TwoButtons;
               c.var_11328 = key(buttons[0].label);
               c.var_12296 = action(buttons[0]);
               c.var_1802 = key(buttons[1].label);
               c.var_12214 = action(buttons[1]);
               c.var_2818 = true;
               c.var_12973 = escape ? class_459.HideWithoutCallback : class_459.NoEscape;
            }
            var screen:Object = ScreenManager.screenError;
            if(screen.isActive)
            {
               screen.HideThisFrame();
            }
            SoundManager.PostEvent("UI_System_ServerPopup_Play");
            screen.DisplayWithParams(c);
            refresh(screen as class_461,c);
            return true;
         }
         catch(e:Error)
         {
            Platform.log("popup failed (" + e.message + "): " + title + ": " + text);
         }
         return false;
      }

      private static function refresh(screen:class_461, c:class_460) : void
      {
         try
         {
            var panel:MovieClip = screen.panelClip;
            rebind(screen.var_877,panel,"am_BodyLong");
            rebind(screen.var_243,panel,"am_BodyNormal");
            rebind(screen.var_5018,panel,"am_TitleSingleLine");
            rebind(screen.var_2804,panel,"am_TitleMultiLine");
            screen.OnInitDisplayWithParams(c);
         }
         catch(e:Error)
         {
            Platform.log("popup text not refreshed: " + e.message);
         }
      }

      private static function rebind(lt:LocalizedText, panel:MovieClip, holder:String) : void
      {
         if(lt == null)
         {
            return;
         }
         var box:MovieClip = panel != null ? GameUtil.GetMovieClip(panel,holder) : null;
         var tf:TextField = box != null ? GameUtil.GetTextField(box,"am_Text") : null;
         if(tf != null && tf !== lt.var_2586)
         {
            tf.visible = lt.var_2586.visible;
            lt.var_2586 = tf;
         }
         lt.var_3581 = lt.var_2390 = lt.var_9180 = "\n";
      }

      public static function close(title:String) : Boolean
      {
         try
         {
            var screen:Object = ScreenManager.screenError;
            if(screen != null && screen.isActive && shownTitle == title && screen.var_6563 === shownConfig)
            {
               screen.Hide();
               shownTitle = null;
               return true;
            }
         }
         catch(e:Error)
         {
         }
         return false;
      }

      public static function press(index:int) : Boolean
      {
         var screen:Object = ScreenManager.screenError;
         if(shown == null || index < 0 || index >= shown.length || screen == null || !screen.isActive)
         {
            return false;
         }
         screen.Hide();
         action(shown[index])(index);
         return true;
      }

      private static function action(button:Object) : Function
      {
         var f:Function = button.action as Function;
         return function(index:uint):void
         {
            if(f != null)
            {
               try
               {
                  f();
               }
               catch(e:Error)
               {
                  Platform.log("popup button failed: " + e.getStackTrace());
               }
            }
         };
      }

      private static function key(label:String) : String
      {
         label = label || "Close";
         var k:String = labels[label];
         if(k == null)
         {
            k = "UI_Excalibur_Button_" + nextLabel++;
            labels[label] = k;
         }
         class_262.var_6052.var_15341.method_65(k,label);
         return k;
      }
   }
}
