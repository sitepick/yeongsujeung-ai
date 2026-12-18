# ML Kit OCR(한국어 포함) 클래스가 릴리스 빌드에서 제거되지 않도록 유지한다.
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_text_common.** { *; }
