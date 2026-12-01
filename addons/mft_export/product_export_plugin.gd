@tool
extends EditorExportPlugin
## Overrides Windows export metadata with values from Product, hiding those fields in the export
## dialog. Change the game name/version/studio in Project Settings only.


func _get_name() -> String:
	return "MFTProductMetadata"


func _supports_platform(platform: EditorExportPlatform) -> bool:
	return platform.get_os_name() == "Windows"


func _get_export_option_overrides(platform: EditorExportPlatform) -> Dictionary:
	if platform.get_os_name() != "Windows":
		return {}
	return {
		"application/product_name": Product.game_name(),
		"application/file_description": Product.game_name(),
		"application/company_name": Product.studio_name(),
		"application/file_version": Product.numeric_version(),
		"application/product_version": Product.numeric_version(),
	}
