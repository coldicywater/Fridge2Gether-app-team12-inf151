import Foundation
import UIKit
import FirebaseAuth

/// Talks to DeepSeek through our Cloudflare Worker (ai-proxy/worker.js).
/// The app never holds the DeepSeek key: it sends the user's Firebase ID token,
/// and the Worker adds the key and picks the model (`deepseek-flash`, which accepts images).
enum DeepSeekService {
    /// Set AI_PROXY_HOST in Secrets.xcconfig, e.g. fridge2gether-ai.yourname.workers.dev
    private static var endpoint: URL? {
        let host = (Bundle.main.object(forInfoDictionaryKey: "AI_PROXY_HOST") as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "https://", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !host.isEmpty, !host.hasPrefix("$(") else { return nil }
        return URL(string: "https://\(host)/chat")
    }

    // MARK: - Scan groceries

    struct ScannedItem: Decodable {
        var name: String
        var quantity: Double?
        var unit: String?
        var shelfLifeDays: Int?
        /// [x, y, width, height], normalized 0...1 from the top-left corner.
        var box: [Double]?

        enum CodingKeys: String, CodingKey { case name, quantity, unit, shelfLifeDays, box }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = (try? c.decode(String.self, forKey: .name)) ?? ""
            quantity = c.lenientDouble(.quantity)
            unit = c.lenientString(.unit)
            shelfLifeDays = c.lenientDouble(.shelfLifeDays).map { Int($0) }
            box = try? c.decode([Double].self, forKey: .box)
        }
    }

    private struct ScanResponse: Decodable {
        var items: [ScannedItem]
    }

    static func scanGroceries(_ image: UIImage) async throws -> [ScannedItem] {
        // A smaller upload means fewer image tokens and a faster answer. 768px is still plenty to read labels.
        let small = ImageProcessor.resized(image, maxSide: 768)
        guard let jpeg = small.jpegData(compressionQuality: 0.7) else {
            throw AppError.message("Could not read the photo.")
        }
        let prompt = """
        You are the grocery scanner inside a fridge app. Look at the photo and list each distinct food item \
        (at most 8). Group identical items into one entry with a count.
        Reply with JSON only, in this shape:
        {"items":[{"name":"Avocado","quantity":2,"unit":"avocados","shelfLifeDays":4,"box":[0.1,0.2,0.3,0.25]}]}
        Rules:
        - name: short English name a person would write on a label, Title case.
        - quantity + unit: count what you see and use the word a person would say.
          - Loose whole items: the food's own plural noun, lowercase: 2 apples, 6 eggs, 3 bananas.
          - Cooked food or leftovers: the dish it's in: 2 plates, 1 bowl, 1 box.
          - Packaged items: the package: 1 carton, 2 bottles, 3 cans, 1 bag.
          - Use g, ml, kg or L only when the label shows the weight or volume.
          - Avoid "pieces" unless nothing else fits.
        - shelfLifeDays: how many days from today it stays good in a home fridge.
        - box: bounding box of the item as [x, y, width, height], each between 0 and 1, origin top-left.
        - If you see no food (a phone, earbuds, a cup, a person...), return {"items":[]} right away.
        """
        let content: [[String: Any]] = [
            ["type": "text", "text": prompt],
            ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64,\(jpeg.base64EncodedString())"]],
        ]
        // Give up after 20 seconds so the user can fill it in by hand instead of waiting.
        let text = try await chat(messages: [["role": "user", "content": content]], timeout: 20)
        let response = try decodeJSON(ScanResponse.self, from: text)
        return response.items.filter { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    // MARK: - Recipes

    private struct RecipeResponse: Decodable {
        var recipes: [Recipe]
    }

    /// `mustUse`: ingredients the user picked to cook with today. Every recipe uses all of them.
    static func recipes(for foods: [Food], mustUse: [Food] = []) async throws -> [Recipe] {
        let inventory: [[String: Any]] = foods.map { food in
            [
                "foodId": food.id,
                "name": food.name,
                "quantity": food.quantityLabel,
                "daysLeft": food.daysLeft,
            ]
        }
        let inventoryJSON = String(
            data: try JSONSerialization.data(withJSONObject: inventory, options: [.sortedKeys]),
            encoding: .utf8
        ) ?? "[]"

        let focus: String
        if mustUse.isEmpty {
            focus = "Suggest 6 dishes. Start with dishes that use items with the smallest daysLeft."
        } else {
            let picked = mustUse.map { "\($0.name) (foodId \($0.id))" }.joined(separator: ", ")
            focus = """
            The user wants to use these today: \(picked).
            Suggest 6 dishes. Each dish must use at least one of these items, and spread the dishes across them.
            Only put two of these items in the same dish when a well-known dish already uses both \
            (tomato + egg: tomato egg stir-fry). Otherwise give each item its own dishes. \
            Never force them together: milk + pork chops is oatmeal and fried pork chops, not milk pork chops.
            """
        }

        let prompt = """
        You give everyday cooking ideas to roommates who want to use up their food before it expires.
        Fridge inventory (daysLeft = days until it expires):
        \(inventoryJSON)

        \(focus)
        What counts as a dish:
        - Only well-known everyday home dishes that people really cook, from any cuisine, \
        called by their common name. Example ideas for tomato: tomato egg stir-fry, tomato pasta, \
        tomato toast, tomato beef stir-fry.
        - Never invent fusion dishes or pair foods that don't normally go together.
        - Other fridge items are optional; add them only where they naturally belong in that dish.
        - Common pantry items (salt, oil, flour, rice, pasta, bread, spices) may be added with foodId null.
        - Ignore inventory items that aren't food.
        Reply with JSON only, in this shape:
        {"recipes":[{"name":"Tomato Egg Stir-Fry","emoji":"🍅","minutes":15,"servings":2,
          "ingredients":[{"name":"Tomato","amount":"2","foodId":"<id from inventory or null>"}],
          "steps":["Scramble the eggs until just set, then set aside."]}]}
        Rules:
        - foodId must be copied exactly from the inventory when the ingredient is in the fridge, otherwise null.
        - 3 or 4 short steps per dish, each one sentence.
        - emoji: one food emoji that fits the dish.
        - If the fridge is empty, suggest 6 easy pantry dishes with every foodId null.
        """
        // DeepSeek's JSON mode sometimes returns empty or cut-off content. Try once more before giving up.
        let messages: [[String: Any]] = [["role": "user", "content": prompt]]
        do {
            return try decodeJSON(RecipeResponse.self, from: try await chat(messages: messages)).recipes
        } catch AppError.message(let text) where text.hasPrefix("AI returned") {
            return try decodeJSON(RecipeResponse.self, from: try await chat(messages: messages)).recipes
        }
    }

    // MARK: - Networking

    private static func chat(messages: [[String: Any]], timeout: TimeInterval = 90) async throws -> String {
        guard let endpoint else {
            throw AppError.message("AI server isn't set up. Add AI_PROXY_HOST to Secrets.xcconfig.")
        }
        guard let user = Auth.auth().currentUser else {
            throw AppError.message("Not signed in yet. Try again in a moment.")
        }
        let token = try await user.getIDToken()
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let body: [String: Any] = [
            "messages": messages,
            "response_format": ["type": "json_object"],
            "temperature": 0.4,
            "stream": false,
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            // The Worker answers with {"error": "..."}; anything else (an HTML page) means the address is wrong.
            let detail = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])
                .flatMap { $0["error"] as? String ?? ($0["error"] as? [String: Any])?["message"] as? String }
            switch status {
            case 401:
                throw AppError.message("AI server rejected the sign-in. Check FIREBASE_PROJECT_ID on the Worker.")
            case 404 where detail == nil:
                throw AppError.message("Can't find the AI server. Check AI_PROXY_HOST in Secrets.xcconfig.")
            default:
                throw AppError.message("AI request failed (\(status)). \(detail ?? "Try again in a moment.")")
            }
        }
        guard
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            let choices = json["choices"] as? [[String: Any]],
            let message = choices.first?["message"] as? [String: Any],
            let content = message["content"] as? String
        else {
            throw AppError.message("AI returned an unexpected response.")
        }
        return content
    }

    /// Models sometimes wrap JSON in ```json fences; strip them before decoding.
    private static func decodeJSON<T: Decodable>(_ type: T.Type, from text: String) throws -> T {
        var cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let start = cleaned.firstIndex(of: "{"), let end = cleaned.lastIndex(of: "}") {
            cleaned = String(cleaned[start...end])
        }
        guard let data = cleaned.data(using: .utf8) else {
            throw AppError.message("AI returned unreadable text.")
        }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw AppError.message("AI returned JSON in an unexpected shape.")
        }
    }
}
