import type {DatingIntention,HangoutPersonality} from '../types'

export type CompatibilityProfile={
  birth_date:string|null
  hangout_personality:HangoutPersonality[]
  custom_hangout_personality:string|null
  dating_intention:DatingIntention|null
}

export type CompatibilityCandidate={
  zodiac_sign:string|null
  hangout_personality:HangoutPersonality[]
  custom_hangout_personality:string|null
  dating_intention:DatingIntention|null
  shared_places:{id:string}[]
}

export function getZodiacSign(birthDate:string|null|undefined):string|null
export function calculateCompatibilityScore(
  viewer:CompatibilityProfile,
  candidate:CompatibilityCandidate,
):number|null
