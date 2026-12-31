import 'package:flutter/widgets.dart';

/// The Tabler icons the app draws (MIT, webfont 3.65.0, licence next to the
/// fonts). A new one: take its code point from the webfont's CSS.
abstract final class TablerIcons {
  static const affiliate = IconData(0xedff, fontFamily: 'TablerIcons');
  static const alarm = IconData(0xea04, fontFamily: 'TablerIcons');
  static const alarmPlus = IconData(0xf631, fontFamily: 'TablerIcons');
  static const alertCircle = IconData(0xea05, fontFamily: 'TablerIcons');
  static const alertTriangle = IconData(0xea06, fontFamily: 'TablerIcons');
  static const alignCenter = IconData(0xea07, fontFamily: 'TablerIcons');
  static const alignLeft = IconData(0xea09, fontFamily: 'TablerIcons');
  static const appWindow = IconData(0xefe6, fontFamily: 'TablerIcons');
  static const archive = IconData(0xea0b, fontFamily: 'TablerIcons');
  static const arrowLeft = IconData(0xea19, fontFamily: 'TablerIcons');
  static const arrowUp = IconData(0xea25, fontFamily: 'TablerIcons');
  static const arrowsDiagonal = IconData(0xea27, fontFamily: 'TablerIcons');
  static const arrowsDiagonalMinimize2 = IconData(
    0xef38,
    fontFamily: 'TablerIcons',
  );
  static const arrowsSort = IconData(0xeb5a, fontFamily: 'TablerIcons');
  static const backspace = IconData(0xea2d, fontFamily: 'TablerIcons');
  static const bell = IconData(0xea35, fontFamily: 'TablerIcons');
  static const bellOff = IconData(0xece9, fontFamily: 'TablerIcons');
  static const bellRingingFilled = IconData(
    0xf725,
    fontFamily: 'TablerIconsFilled',
  );
  static const bold = IconData(0xeb7b, fontFamily: 'TablerIcons');
  static const boltFilled = IconData(0x10021, fontFamily: 'TablerIconsFilled');
  static const brightnessHalf = IconData(0xee1a, fontFamily: 'TablerIcons');
  static const brush = IconData(0xebb8, fontFamily: 'TablerIcons');
  static const bulb = IconData(0xea51, fontFamily: 'TablerIcons');
  static const calculator = IconData(0xeb80, fontFamily: 'TablerIcons');
  static const calendarEvent = IconData(0xea52, fontFamily: 'TablerIcons');
  static const check = IconData(0xea5e, fontFamily: 'TablerIcons');
  static const checklist = IconData(0xf074, fontFamily: 'TablerIcons');
  static const chevronDown = IconData(0xea5f, fontFamily: 'TablerIcons');
  static const chevronLeft = IconData(0xea60, fontFamily: 'TablerIcons');
  static const chevronRight = IconData(0xea61, fontFamily: 'TablerIcons');
  static const chevronUp = IconData(0xea62, fontFamily: 'TablerIcons');
  static const circle = IconData(0xea6b, fontFamily: 'TablerIcons');
  static const circleCheckFilled = IconData(
    0xf704,
    fontFamily: 'TablerIconsFilled',
  );
  static const circlePlusFilled = IconData(
    0xfef9,
    fontFamily: 'TablerIconsFilled',
  );
  static const clock = IconData(0xea70, fontFamily: 'TablerIcons');
  static const code = IconData(0xea77, fontFamily: 'TablerIcons');
  static const colorSwatch = IconData(0xeb61, fontFamily: 'TablerIcons');
  static const columns3 = IconData(0xf6d6, fontFamily: 'TablerIcons');
  static const copy = IconData(0xea7a, fontFamily: 'TablerIcons');
  static const database = IconData(0xea88, fontFamily: 'TablerIcons');
  static const deviceFloppy = IconData(0xeb62, fontFamily: 'TablerIcons');
  static const dots = IconData(0xea95, fontFamily: 'TablerIcons');
  static const dotsVertical = IconData(0xea94, fontFamily: 'TablerIcons');
  static const droplet = IconData(0xea97, fontFamily: 'TablerIcons');
  static const edit = IconData(0xea98, fontFamily: 'TablerIcons');
  static const eye = IconData(0xea9a, fontFamily: 'TablerIcons');
  static const eyeFilled = IconData(0xf679, fontFamily: 'TablerIconsFilled');
  static const file = IconData(0xeaa4, fontFamily: 'TablerIcons');
  static const fileImport = IconData(0xedea, fontFamily: 'TablerIcons');
  static const filePlus = IconData(0xeaa0, fontFamily: 'TablerIcons');
  static const fileText = IconData(0xeaa2, fontFamily: 'TablerIcons');
  static const fileTypePdf = IconData(0xfb10, fontFamily: 'TablerIcons');
  static const fileZip = IconData(0xed4e, fontFamily: 'TablerIcons');
  static const flameFilled = IconData(0x100c6, fontFamily: 'TablerIconsFilled');
  static const folder = IconData(0xeaad, fontFamily: 'TablerIcons');
  static const folderFilled = IconData(0xf749, fontFamily: 'TablerIconsFilled');
  static const folderOpen = IconData(0xfaf7, fontFamily: 'TablerIcons');
  static const folderPlus = IconData(0xeaab, fontFamily: 'TablerIcons');
  static const folderSymlink = IconData(0xf91b, fontFamily: 'TablerIcons');
  static const gauge = IconData(0xeab1, fontFamily: 'TablerIcons');
  static const heading = IconData(0xee9b, fontFamily: 'TablerIcons');
  static const history = IconData(0xebea, fontFamily: 'TablerIcons');
  static const home = IconData(0xeac1, fontFamily: 'TablerIcons');
  static const infoCircle = IconData(0xeac5, fontFamily: 'TablerIcons');
  static const italic = IconData(0xeb93, fontFamily: 'TablerIcons');
  static const layout = IconData(0xeadb, fontFamily: 'TablerIcons');
  static const layoutColumns = IconData(0xead4, fontFamily: 'TablerIcons');
  static const layoutDashboard = IconData(0xf02c, fontFamily: 'TablerIcons');
  static const layoutGrid = IconData(0xedba, fontFamily: 'TablerIcons');
  static const layoutRows = IconData(0xead8, fontFamily: 'TablerIcons');
  static const layoutSidebarRight = IconData(0xead9, fontFamily: 'TablerIcons');
  static const link = IconData(0xeade, fontFamily: 'TablerIcons');
  static const list = IconData(0xeb6b, fontFamily: 'TablerIcons');
  static const listNumbers = IconData(0xef11, fontFamily: 'TablerIcons');
  static const lock = IconData(0xeae2, fontFamily: 'TablerIcons');
  static const maximize = IconData(0xeaea, fontFamily: 'TablerIcons');
  static const menu2 = IconData(0xec42, fontFamily: 'TablerIcons');
  static const moodSmile = IconData(0xeaf7, fontFamily: 'TablerIcons');
  static const moonFilled = IconData(0xf684, fontFamily: 'TablerIconsFilled');
  static const movie = IconData(0xeafa, fontFamily: 'TablerIcons');
  static const music = IconData(0xeafc, fontFamily: 'TablerIcons');
  static const note = IconData(0xeb6d, fontFamily: 'TablerIcons');
  static const package = IconData(0xeaff, fontFamily: 'TablerIcons');
  static const palette = IconData(0xeb01, fontFamily: 'TablerIcons');
  static const paperclip = IconData(0xeb02, fontFamily: 'TablerIcons');
  static const password = IconData(0xf4ca, fontFamily: 'TablerIcons');
  static const pencil = IconData(0xeb04, fontFamily: 'TablerIcons');
  static const pencilFilled = IconData(
    0x101cf,
    fontFamily: 'TablerIconsFilled',
  );
  static const photo = IconData(0xeb0a, fontFamily: 'TablerIcons');
  static const photoOff = IconData(0xecf6, fontFamily: 'TablerIcons');
  static const pin = IconData(0xec9c, fontFamily: 'TablerIcons');
  static const pinFilled = IconData(0xf68d, fontFamily: 'TablerIconsFilled');
  static const plus = IconData(0xeb0b, fontFamily: 'TablerIcons');
  static const refresh = IconData(0xeb13, fontFamily: 'TablerIcons');
  static const replace = IconData(0xebc7, fontFamily: 'TablerIcons');
  static const restore = IconData(0xfafd, fontFamily: 'TablerIcons');
  static const robot = IconData(0xf00b, fontFamily: 'TablerIcons');
  static const ruler2 = IconData(0xeed2, fontFamily: 'TablerIcons');
  static const rulerMeasure = IconData(0xf291, fontFamily: 'TablerIcons');
  static const scale = IconData(0xebc2, fontFamily: 'TablerIcons');
  static const search = IconData(0xeb1c, fontFamily: 'TablerIcons');
  static const settings = IconData(0xeb20, fontFamily: 'TablerIcons');
  static const settingsAutomation = IconData(0xeed6, fontFamily: 'TablerIcons');
  static const settingsFilled = IconData(
    0xf69e,
    fontFamily: 'TablerIconsFilled',
  );
  static const sortAscendingLetters = IconData(
    0xef18,
    fontFamily: 'TablerIcons',
  );
  static const sortDescending = IconData(0xeb27, fontFamily: 'TablerIcons');
  static const sparkles = IconData(0xf6d7, fontFamily: 'TablerIcons');
  static const squareCheck = IconData(0xeb28, fontFamily: 'TablerIcons');
  static const starFilled = IconData(0xf6a6, fontFamily: 'TablerIconsFilled');
  static const sunFilled = IconData(0xf6a9, fontFamily: 'TablerIconsFilled');
  static const table = IconData(0xeba1, fontFamily: 'TablerIcons');
  static const tag = IconData(0x10096, fontFamily: 'TablerIcons');
  static const temperature = IconData(0xeb38, fontFamily: 'TablerIcons');
  static const textSize = IconData(0xf2b1, fontFamily: 'TablerIcons');
  static const trash = IconData(0xeb41, fontFamily: 'TablerIcons');
  static const trashX = IconData(0xef88, fontFamily: 'TablerIcons');
  static const world = IconData(0xeb54, fontFamily: 'TablerIcons');
  static const x = IconData(0xeb55, fontFamily: 'TablerIcons');
}
