import { guideRoutes } from "../../docs/guide";

export const dynamicParams = false;
const routes = guideRoutes("examples");
export const generateStaticParams = routes.generateStaticParams;
export const generateMetadata = routes.generateMetadata;
export default routes.Page;
