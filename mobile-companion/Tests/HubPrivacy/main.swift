import Foundation
import SwiftUI
precondition(!HubHealthPrivacy.protected(.active))
precondition(HubHealthPrivacy.protected(.inactive))
precondition(HubHealthPrivacy.protected(.background))
var review=HealthPermissionReview()
let ticket=review.begin(batch:true)!
review.dataHidden()
precondition(review.finish(ticket,batch:true,completed:true) && review.batchReviewCompleted)
print("PASS active/inactive/background privacy policy and permission review retained; no HealthKit or user record access.")
