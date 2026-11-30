import Svg, { Circle, Path } from "react-native-svg";
import { C } from "../theme";

type P = { size?: number; color?: string };
const base = (size: number, color: string, d: React.ReactNode) => (
  <Svg width={size} height={size} viewBox="0 0 24 24" fill="none" stroke={color} strokeWidth={2.1} strokeLinecap="round" strokeLinejoin="round">
    {d}
  </Svg>
);
export const IconClose = ({ size = 18, color = C.ink }: P) => base(size, color, <Path d="M6 6l12 12M18 6 6 18" />);
export const IconSearch = ({ size = 18, color = C.ink3 }: P) => base(size, color, <><Circle cx="10.5" cy="10.5" r="6.5" /><Path d="m15.5 15.5 5 5" /></>);
export const IconLocate = ({ size = 20, color = C.ink }: P) => (
  <Svg width={size} height={size} viewBox="0 0 24 24"><Path d="M20 4 3.5 10.8l7 2.7 2.7 7z" fill={color} /></Svg>
);
export const IconBack = ({ size = 18, color = C.ink }: P) => base(size, color, <Path d="M15 5l-7 7 7 7" />);
export const IconRoute = ({ size = 18, color = "#fff" }: P) => base(size, color, <Path d="M3 11 22 2 13 21 11 13z" />);
export const IconCube = ({ size = 20, color = C.ink }: P) => base(size, color, <><Path d="m12 3 8.5 4.7v8.6L12 21l-8.5-4.7V7.7z" /><Path d="M12 12 3.5 7.7M12 12l8.5-4.3M12 12v9" /></>);
export const IconGlobe = ({ size = 18, color = C.ink }: P) => base(size, color, <><Circle cx="12" cy="12" r="9" /><Path d="M3 12h18M12 3a13 13 0 0 1 0 18M12 3a13 13 0 0 0 0 18" /></>);
