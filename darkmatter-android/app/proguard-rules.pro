# JSch 通过类名字符串反射加载 KEX / 加密 / MAC / 签名等实现类，
# 关闭裁剪和重命名会直接导致运行时 SSH 握手失败。
-keep class com.jcraft.jsch.** { *; }
-keep interface com.jcraft.jsch.** { *; }
-dontwarn com.jcraft.jsch.**
