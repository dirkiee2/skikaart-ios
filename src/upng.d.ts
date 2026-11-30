declare module "upng-js" {
  interface Image {
    width: number;
    height: number;
  }
  const UPNG: {
    decode(buf: ArrayBuffer): Image;
    toRGBA8(img: Image): ArrayBuffer[];
  };
  export default UPNG;
}
