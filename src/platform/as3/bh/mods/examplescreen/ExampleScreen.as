package bh.mods.examplescreen
{
   import flash.display.MovieClip;

   public class ExampleScreen extends ScreenBase
   {
      public function ExampleScreen(game:GameCore)
      {
         super(game,"a_ScreenPopUpLegal","am_PanelInternal","UI_InformationTiles");
         mFadeInAnim = "FadeIn";
         mFadeOutAnim = "FadeOut";
         mbHideOnClear = false;
         mbOverlay = true;
      }

      override public function OnCreateScreen() : void
      {
         addLocalizedText(panelClip,"am_Header",ExampleScreenMod.KEY_HEADER,Localization.var_14142);
         method_552();
         var container:MovieClip = GameUtil.GetMovieClip(panelClip,"am_Container");
         method_6519(panelClip,false,true);
         var y:Number = -160;
         for each(var key:String in ExampleScreenMod.KEYS_BODY)
         {
            var line:MovieClip = UIManager.CreateUIObject("a_LegalText","UI_InformationTiles");
            var text:LocalizedText = addLocalizedText(line,"am_Text",key,Localization.FONT_15_SLIM);
            line.x = -326;
            line.y = y;
            y += 10 + text.method_4291();
            container.addChild(line);
         }
         var_12647 = 1;
         var_7383 = 0;
      }

      override public function HandleInput(param1:int) : Boolean
      {
         if(!ShouldHandleInput())
         {
            return false;
         }
         switch(param1)
         {
            case 11:
            case 17:
            case 18:
            case 19:
            case 23:
               Hide();
               return true;
            default:
               return true;
         }
      }
   }
}
