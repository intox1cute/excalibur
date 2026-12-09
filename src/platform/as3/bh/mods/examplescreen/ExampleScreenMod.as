package bh.mods.examplescreen
{
   import bh.platform.Hooks;
   import flash.events.MouseEvent;

   public final class ExampleScreenMod
   {
      public static const KEY_BUTTON:String = "BH_ExampleScreen_Button";
      public static const KEY_BUTTON_DESC:String = "BH_ExampleScreen_Button_Desc";
      public static const KEY_HEADER:String = "BH_ExampleScreen_Header";
      public static const KEYS_BODY:Array = ["BH_ExampleScreen_Line1","BH_ExampleScreen_Line2","BH_ExampleScreen_Line3"];

      private static const STRINGS:Object = {
         "BH_ExampleScreen_Button":"Mods",
         "BH_ExampleScreen_Button_Desc":"Excalibur mods",
         "BH_ExampleScreen_Header":"Example screen",
         "BH_ExampleScreen_Line1":"This screen was added by the example mod (bh.mods.examplescreen).",
         "BH_ExampleScreen_Line2":"It is a ScreenBase subclass using the game's own art, text and input handling.",
         "BH_ExampleScreen_Line3":"Press Back to return to the main menu."
      };

      public static const STORE:uint = 7;

      private static var screen:ModsScreen;
      private static var menu:ScreenMainMenu;

      public function ExampleScreenMod()
      {
      }

      public static function register() : void
      {
         Hooks.mainMenuButtonsBuilt.add(onButtonsBuilt);
         Hooks.mainMenuInput.add(onInput);
      }

      private static function addStrings() : void
      {
         if(Localization.var_14944 == null)
         {
            return;
         }
         for(var key:String in STRINGS)
         {
            if(!Localization.var_14944.var_15341.exists(key))
            {
               Localization.var_14944.var_15341.method_65(key,STRINGS[key]);
            }
         }
      }

      private static function onButtonsBuilt(m:ScreenMainMenu) : void
      {
         addStrings();
         menu = m;
         if(m.var_9842 != null && m.var_5372 != null && m.var_9842[STORE] != KEY_BUTTON)
         {
            m.var_9842[STORE] = KEY_BUTTON;
            m.var_5372[STORE] = KEY_BUTTON_DESC;
            m.rebuildButtons();
            return;
         }
         var store:UiClip = m.buttons[STORE];
         if(store != null)
         {
            store.mButtonClickFunc = onClick;
         }
      }

      private static function onClick(e:MouseEvent, id:uint) : void
      {
         if(menu != null)
         {
            ScreenBase.setFocus(menu);
         }
         open();
      }

      private static function onInput(m:ScreenMainMenu, input:int, device:InputDevice) : Boolean
      {
         if((input == 11 || input == 17 || input == 23) && m.GetCursorIndex() == STORE && device != null)
         {
            DeviceManager.UnassignAllDevices();
            if(DeviceManager.ActivateAndGetDevice(device.mType,device.mControllerID) != null)
            {
               open();
            }
            return true;
         }
         return false;
      }

      public static function open() : void
      {
         if(screen == null || ScreenManager.allScreens.indexOf(screen) < 0)
         {
            screen = new ModsScreen(ScreenManager.owner);
            ScreenManager.registerScreen(screen);
            if(ScreenManager.screenNewsPage != null)
            {
               screen.registrationIndex = ScreenManager.screenNewsPage.registrationIndex;
            }
         }
         screen.Display();
      }
   }
}
