// Build on a trusted Mac or Linux host. The Docker context contains only
// the verified upstream executable and its license.
import { createHash } from "node:crypto";
import { createReadStream, mkdtempSync, mkdirSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";

const version="1.1.0";
const [arch=process.arch==="arm64"?"arm64":"amd64",archive] = process.argv.slice(2);
const release = {
  arm64:["aarch64","67833de34dfd5c33f88e852c57fc50749e553b6c4efb4d2f324f7ed44592eb5e"],
  amd64:["x86_64","09ff3c593fea638645f071605716335203fc10c4fa6ee7b3855dc3be14819068"],
};
if (!Object.hasOwn(release,arch)) throw Error("Choose arm64 or amd64");
const [abi,sha256]=release[arch as keyof typeof release];
// A cross-platform build must not replace the host architecture used by local tests.
const image="rble-rustfs:"+version+((arch==="arm64") === (process.arch==="arm64")?"":"-"+arch);
const tmp=mkdtempSync(join(tmpdir(),"rble-storage-"));
const context=join(tmp,"build");
function execute(...args:string[]) {
  const child=Bun.spawnSync(args,{stdout:"inherit",stderr:"inherit",stdin:"ignore"});
  if(child.exitCode!==0)throw Error(args[0]+" failed");
}
async function verify(path:string, expected:string) {
  const hash=createHash("sha256");
  for await (const chunk of createReadStream(path)) hash.update(chunk);
  if(hash.digest("hex")!==expected) throw Error("Unexpected upstream SHA-256");
}
try{
  mkdirSync(context,{mode:0o700});
  const name="rustfs-linux-"+abi+"-gnu-v"+version+".zip";
  const zip=archive ? resolve(archive):join(tmp,name);
  const license=join(context,"LICENSE.rustfs");
  const fetch=["curl","-fsSL","--proto","=https","--proto-redir","=https","--retry","3"];
  if(!archive) execute(...fetch,"https://github.com/rustfs/rustfs/releases/download/"+version+"/"+name,"-o",zip);
  await verify(zip,sha256);
  execute(...fetch,"https://raw.githubusercontent.com/rustfs/rustfs/"+version+"/LICENSE","-o",license);
  await verify(license,"8ef87773cd6df917c9cf75bdb3075d92b78ad4cdf8e51d6c98030292442524d8");
  execute("unzip","-q",zip,"rustfs","-d",context);
  // Optional trusted LLVM tool. Only remove debug sections, keep symbols,
  // the binary's license and the signed source archive unchanged.
  if(process.env.RBLE_LLVM_STRIP) execute(process.env.RBLE_LLVM_STRIP,"--strip-debug",join(context,"rustfs"));
  execute("docker","build","--platform","linux/"+arch,"-f",join(import.meta.dir,"../RustFS.Dockerfile"),
    "-t",image,context);
  console.log("Built",image,"linux/"+arch);
}finally{
  rmSync(tmp,{recursive:true,force:true});
}
